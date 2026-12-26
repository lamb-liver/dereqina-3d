import Foundation
import Security

struct EnergySnapshot: Codable {
    let role: String
    let server: String
    let current: Int
    let max: Int
    let restore: Int?
    let fetchedAt: Date

    struct Live {
        let current: Int
        let max: Int
        let secondsToFull: Int?
    }

    func live(at now: Date) -> Live {
        if current >= max { return Live(current: max, max: max, secondsToFull: 0) }
        // One point per 360 s. The first point can be part-way through its cycle.
        let total = (max - current) * 360
        guard let restore, restore > total - 360, restore <= total else {
            return Live(current: current, max: max, secondsToFull: nil)
        }
        let elapsed = Int(Swift.min(Double(restore), Swift.max(0, now.timeIntervalSince(fetchedAt))))
        let left = restore - elapsed
        return Live(current: max - (left + 359) / 360, max: max, secondsToFull: left)
    }
}

// Accessed on the main thread. A new generation invalidates even same-role relinks.
final class EnergySession {
    struct Store {
        var read = PetKeychain.read
        var write = PetKeychain.write
        var insertIfAbsent: (String, String) throws -> Void = { _, _ in throw PetKeychain.Failure.invalid }
        var remove: (String) -> Safety.SecretDeleteResult = { PetKeychain.delete($0) }
    }
    private struct Credentials: Codable, Equatable {
        let role, server, id, token: String
    }
    static let account = "session.v1"
    private static let formatKey = "pet.hoyolab.combined"
    // Only random Keychain account suffixes go in defaults. Keep older slots
    // for explicit unlink, including any item whose read-back failed.
    private static let recoverySlotsKey = "pet.hoyolab.recoverySlots"
    private static let activeSlotKey = "pet.hoyolab.activeSlot"
    private var recoverySlots: [String] {
        (defaults.stringArray(forKey: Self.recoverySlotsKey) ?? []).filter { UUID(uuidString: $0) != nil }
    }
    private func account(for slot: String) -> String { Self.account + "." + slot }
    private var activeAccount: String {
        guard let slot = defaults.string(forKey: Self.activeSlotKey), recoverySlots.contains(slot) else { return Self.account }
        return account(for: slot)
    }
    private static let pauseKey = "pet.hoyolab.paused"
    private static let legacyConsent = "pet.hoyolab.legacyApproved"
    private static let cleanupKey = "pet.hoyolab.cleanup"
    enum Pause: String { case keychain, expired, legacy, missingCredentials }
    var requiresRelink: Bool { pause == .expired || pause == .missingCredentials }
    private(set) var pause: Pause?
    enum Account { case none, temporary, permanent }
    private(set) var accountState: Account = .none
    var temporary: Bool { accountState == .temporary }
    var linked: Bool { accountState != .none }
    var unlinkTitle: String { "解除目前帳號 \(maskedRole)…" }
    var accountLabel: String { "\(temporary ? "僅本次" : "永久連動") · UID \(maskedRole) · \(ZZZServer.title(for: server))" }
    private static let offlineKey = "pet.hoyolab.offline"
    private static let hiddenKey = "pet.hoyolab.pauseWhenHidden"
    private(set) var offline: Bool
    private(set) var pauseWhenHidden: Bool
    private var hidden = false
    var backgroundAllowed: Bool { !offline && !(hidden && pauseWhenHidden) }
    var canRefresh: Bool { linked && !offline && !fetching && !requiresRelink && !needsCleanup }
    var canRecover: Bool { canRefresh && accountState == .permanent && pause == .keychain }
    var canLink: Bool { !linked && !needsCleanup && !offline }
    private var manualRefresh = false
    private var verification: UUID?
    private var cancelVerification: (() -> Void)?
    private var credentials: Credentials?
    var needsCleanup: Bool { defaults.bool(forKey: Self.cleanupKey) }
    var retryTitle: String {
        switch pause {
        case .expired, .missingCredentials: return "請先解除目前帳號再連動"
        case .legacy: return "讀取舊版連動資料…"
        case .keychain: return "重試或重新驗證…"
        case nil: return "立即重新整理"
        }
    }
    typealias Fetch = (String, String, String, String, @escaping (Result<ZZZNote, Error>) -> Void) -> () -> Void
    private var cancelRefresh: (() -> Void)?
    private let defaults: UserDefaults
    private let store: Store
    private let fetch: Fetch
    private var generation = UUID()
    private var nextPoll = Date.distantPast
    private var wasFull: Bool?
    private static let cacheKey = "pet.hoyolab.snapshot.v2"
    private(set) var role: String
    private(set) var server: String
    private(set) var snapshot: EnergySnapshot?
    private(set) var vitality: (Int, Int)?
    private(set) var cardSign: Bool?
    private(set) var videoStore: String?
    private(set) var error: String?
    private(set) var fetching = false
    var updated: (() -> Void)?
    var maskedRole: String { Safety.maskUID(role) }

    init(defaults: UserDefaults = PetRuntime.defaults, store: Store = Store(insertIfAbsent: PetKeychain.insertIfAbsent), fetch: @escaping Fetch = HoYoLABZZZ.fetch) {
        self.defaults = defaults
        self.store = store
        self.fetch = fetch
        role = defaults.string(forKey: "pet.hoyolab.role") ?? ""
        server = defaults.string(forKey: "pet.hoyolab.server") ?? "prod_gf_jp"
        offline = defaults.bool(forKey: Self.offlineKey)
        pauseWhenHidden = defaults.object(forKey: Self.hiddenKey) as? Bool ?? true
        if !needsCleanup && defaults.bool(forKey: "pet.hoyolab.enabled") && !role.isEmpty {
            accountState = .permanent
        } else {
            role = ""
            server = "prod_gf_jp"
        }
        if linked {
            if let value = defaults.string(forKey: Self.pauseKey), let reason = Pause(rawValue: value) {
                pause = reason
                switch reason {
                case .expired: error = ZZZNoteError.notLoggedIn.localizedDescription
                case .missingCredentials: error = "找不到可用的連動資料，請重新連動 HoYoLAB。"
                case .keychain, .legacy: error = "同步已暫停，請重試或重新驗證。"
                }
            } else if !defaults.bool(forKey: Self.formatKey) && !defaults.bool(forKey: Self.legacyConsent) {
                pause = .legacy
                error = "請選「讀取舊版連動資料…」繼續。"
            }
        }
        if linked, let bytes = defaults.data(forKey: Self.cacheKey),
           let saved = try? JSONDecoder().decode(EnergySnapshot.self, from: bytes),
           saved.server == server, saved.role == role, (1...100000).contains(saved.max),
           (0...saved.max).contains(saved.current) {
            snapshot = saved
            wasFull = saved.current >= saved.max
        }
    }

    private func cancelSync() {
        generation = UUID()
        let cancel = cancelRefresh
        cancelRefresh = nil
        if fetching { nextPoll = .distantPast }
        fetching = false
        manualRefresh = false
        cancel?()
    }

    private func stopVerification() {
        verification = nil
        let cancel = cancelVerification
        cancelVerification = nil
        cancel?()
    }

    func setOffline(_ enabled: Bool) {
        guard offline != enabled else { return }
        offline = enabled
        defaults.set(enabled, forKey: Self.offlineKey)
        if enabled {
            stopVerification()
            cancelSync()
        }
    }

    func setPauseWhenHidden(_ enabled: Bool) {
        pauseWhenHidden = enabled
        defaults.set(enabled, forKey: Self.hiddenKey)
        setHidden(hidden)
    }

    func setHidden(_ value: Bool) {
        hidden = value
        if !backgroundAllowed && fetching && !manualRefresh { cancelSync() }
    }

    private func reset() {
        stopVerification()
        cancelSync()
        nextPoll = .distantPast
        credentials = nil
        pause = nil
        accountState = .none
        role = ""
        server = "prod_gf_jp"
        snapshot = nil
        wasFull = nil
        error = nil
        vitality = nil
        cardSign = nil
        videoStore = nil
        defaults.removeObject(forKey: Self.pauseKey)
        defaults.removeObject(forKey: Self.legacyConsent)
        defaults.removeObject(forKey: Self.cacheKey)
        // Never migrate unscoped values from earlier versions.
        for key in ["current", "max", "restore", "fetchedAt"] {
            defaults.removeObject(forKey: "pet.hoyolab." + key)
        }
    }

    private func canVerify(_ role: String, _ server: String, recovering: Bool) -> Bool {
        recovering ? (canRecover && self.role == role && self.server == server) : canLink
    }

    func verify(role: String, server: String, id: String, token: String, recovering: Bool = false,
                completion: @escaping (Result<ZZZNote, Error>) -> Void) -> () -> Void {
        guard canVerify(role, server, recovering: recovering), verification == nil else {
            completion(.failure(ZZZNoteError.network))
            return {}
        }
        let ticket = UUID()
        verification = ticket
        let cancel = fetch(role, server, id, token) { [weak self] result in
            guard let self, self.verification == ticket, self.canVerify(role, server, recovering: recovering) else { return }
            self.verification = nil
            self.cancelVerification = nil
            completion(result)
        }
        if verification == ticket { cancelVerification = cancel }
        return { [weak self] in
            if self?.verification == ticket { self?.stopVerification() }
        }
    }

    var confirmedFull: Bool { confirmedFull(at: Date()) }

    private func confirmedFull(at now: Date) -> Bool {
        guard linked, !offline, !fetching, error == nil, pause == nil, let value = snapshot,
              value.current >= value.max else { return false }
        return [.synced, .estimating].contains(freshness(at: now))
    }

    // The form calls this only after a successful verification. One item prevents
    // mixed account/token pairs if Keychain denies the write or the app exits.
    func link(role: String, server: String, id: String, token: String, verified: ZZZNote? = nil, remember: Bool = true) throws {
        guard canLink, verification == nil, !role.isEmpty, !server.isEmpty,
              let (uid, secret) = HoYoLABZZZ.credentials(id: id, token: token) else { throw PetKeychain.Failure.invalid }
        let pair = Credentials(role: role, server: ZZZServer.saved(server), id: uid, token: secret)
        if remember {
            try store.write(Self.account, String(decoding: try JSONEncoder().encode(pair), as: UTF8.self))
        }
        reset()
        accountState = remember ? .permanent : .temporary
        credentials = pair
        self.role = role
        self.server = pair.server
        if remember {
            defaults.set(role, forKey: "pet.hoyolab.role")
            defaults.set(self.server, forKey: "pet.hoyolab.server")
            defaults.set(true, forKey: Self.formatKey)
            defaults.set(true, forKey: "pet.hoyolab.enabled")
        }
        if let verified {
            accept(verified)
            wasFull = verified.current >= verified.max
            nextPoll = Date(timeIntervalSinceNow: 600)
        }
    }

    // Called only by the successful verification callback for the locked UID
    // and server. Never overwrite an inaccessible item or retry it interactively.
    func recover(role: String, server: String, id: String, token: String, verified: ZZZNote) throws {
        guard canVerify(role, server, recovering: true), verification == nil,
              let (uid, secret) = HoYoLABZZZ.credentials(id: id, token: token) else {
            throw PetKeychain.Failure.invalid
        }
        let pair = Credentials(role: role, server: server, id: uid, token: secret)
        let slot = UUID().uuidString
        let key = account(for: slot)
        try store.insertIfAbsent(key, String(decoding: try JSONEncoder().encode(pair), as: UTF8.self))
        defaults.set(recoverySlots + [slot], forKey: Self.recoverySlotsKey)
        let saved = try store.read(key)
        guard try JSONDecoder().decode(Credentials.self, from: Data(saved.utf8)) == pair else {
            throw PetKeychain.Failure.invalid
        }
        defaults.set(slot, forKey: Self.activeSlotKey)
        defaults.set(true, forKey: Self.formatKey)
        defaults.removeObject(forKey: Self.legacyConsent)
        credentials = pair
        accept(verified)
        nextPoll = Date(timeIntervalSinceNow: 600)
        updated?()
    }

    @discardableResult
    func unlink() -> Safety.SecretDeleteResult {
        let clearKeychain = accountState == .permanent || needsCleanup
        // Persist the barrier before removing any part of the saved account.
        if clearKeychain { defaults.set(true, forKey: Self.cleanupKey) }
        reset()
        for key in ["enabled", "role", "server", "combined"] { defaults.removeObject(forKey: "pet.hoyolab." + key) }
        guard clearKeychain else { return Safety.SecretDeleteResult() }
        for key in recoverySlots.map({ account(for: $0) }) + [Self.account, HoYoLABZZZ.ltokenAccount, HoYoLABZZZ.ltuidAccount] {
            let result = store.remove(key)
            if !result.ok {
                error = "鑰匙圈待清理。" + result.error
                return result
            }
        }
        defaults.removeObject(forKey: Self.activeSlotKey)
        defaults.removeObject(forKey: Self.recoverySlotsKey)
        defaults.removeObject(forKey: Self.cleanupKey)
        return Safety.SecretDeleteResult()
    }

    private func loadCredentials(manual: Bool) throws -> Credentials {
        if let credentials { return credentials }
        let pair: Credentials
        if defaults.bool(forKey: Self.formatKey) {
            let raw = try store.read(activeAccount)
            guard let saved = try? JSONDecoder().decode(Credentials.self, from: Data(raw.utf8)),
                  saved.role == role, saved.server == server else { throw PetKeychain.Failure.invalid }
            pair = saved
        } else {
            guard manual || defaults.bool(forKey: Self.legacyConsent) else { throw PetKeychain.Failure.status(errSecInteractionNotAllowed) }
            let id = try store.read(HoYoLABZZZ.ltuidAccount)
            let token = try store.read(HoYoLABZZZ.ltokenAccount)
            pair = Credentials(role: role, server: server, id: id, token: token)
        }
        guard let checked = HoYoLABZZZ.credentials(id: pair.id, token: pair.token),
              checked.0 == pair.id, checked.1 == pair.token else { throw PetKeychain.Failure.invalid }
        credentials = pair
        return pair
    }

    private func suspend(_ reason: Pause, _ message: String) {
        credentials = nil
        pause = reason
        if !temporary { defaults.set(reason.rawValue, forKey: Self.pauseKey) }
        error = message
    }

    // Run only after the server accepts this account. Keep both legacy items
    // for rollback. A failed migration must not discard the live session.
    private func migrateLegacyCredentials() {
        guard !defaults.bool(forKey: Self.formatKey), let pair = credentials else { return }
        defaults.set(true, forKey: Self.legacyConsent)
        do {
            let encoded = String(decoding: try JSONEncoder().encode(pair), as: UTF8.self)
            try store.insertIfAbsent(Self.account, encoded)
            let raw = try store.read(Self.account)
            guard try JSONDecoder().decode(Credentials.self, from: Data(raw.utf8)) == pair else {
                throw PetKeychain.Failure.invalid
            }
            defaults.set(true, forKey: Self.formatKey)
            defaults.removeObject(forKey: Self.legacyConsent)
        } catch {
            self.error = "同步成功，未能驗證合併憑證。舊資料已保留，重開後可能需要授權。"
        }
    }

    private func accept(_ note: ZZZNote) {
        error = nil
        pause = nil
        if !temporary { defaults.removeObject(forKey: Self.pauseKey) }
        let value = EnergySnapshot(role: role, server: server, current: note.current,
                                   max: note.max, restore: note.restore, fetchedAt: Date())
        snapshot = value
        vitality = note.vitality
        cardSign = note.cardSignDone
        videoStore = note.videoStore
        if !temporary {
            migrateLegacyCredentials()
            defaults.set(try? JSONEncoder().encode(value), forKey: Self.cacheKey)
        }
    }

    // A manual retry can recheck the same item silently. Timers cannot
    // dismiss a pause. No refresh path can request a system password.
    func refresh(force: Bool = false, userInitiated: Bool = false) {
        guard canRefresh, verification == nil, pause == nil || userInitiated, userInitiated || backgroundAllowed,
              force || userInitiated || Date() >= nextPoll else { return }
        manualRefresh = userInitiated
        fetching = true
        let ticket = generation
        nextPoll = Date(timeIntervalSinceNow: 600)
        let pair: Credentials
        do {
            pair = try loadCredentials(manual: userInitiated)
        } catch {
            guard generation == ticket else { return }
            fetching = false
            switch error {
            case PetKeychain.Failure.invalid, PetKeychain.Failure.status(errSecItemNotFound):
                suspend(.missingCredentials, error.localizedDescription)
            default:
                suspend(.keychain, "無法讀取已儲存的連動資料，請重試或重新驗證。")
            }
            updated?()
            return
        }
        guard generation == ticket, !offline else { return }
        pause = nil
        if !temporary { defaults.removeObject(forKey: Self.pauseKey) }
        error = nil
        let cancel = fetch(role, server, pair.id, pair.token) { [weak self] result in
            guard let self, !Safety.staleHoYoLABResponse(ticket: ticket, epoch: self.generation, linked: self.linked) else { return }
            self.generation = UUID()
            self.cancelRefresh = nil
            self.fetching = false
            switch result {
            case .success(let note): self.accept(note)
            case .failure(let error):
                if case ZZZNoteError.notLoggedIn = error { self.suspend(.expired, error.localizedDescription) }
                else { self.error = (error as? ZZZNoteError ?? .network).localizedDescription }
            }
            self.updated?()
        }
        if generation == ticket { cancelRefresh = cancel }
    }

    func freshness(at now: Date = Date()) -> Polish.EnergyFreshness {
        if offline { return .offline }
        let auth = pause == .expired
        let offline = error != nil && !auth
        return Polish.classifyFreshness(linked: linked, fetching: fetching, hasSnapshot: snapshot != nil,
                                        authExpired: auth, offline: offline,
                                        fetchedAt: snapshot?.fetchedAt.timeIntervalSince1970 ?? 0,
                                        now: now.timeIntervalSince1970)
    }

    func freshnessLine(at now: Date = Date(), compact: Bool = false) -> String {
        if offline { return compact ? "完全離線" : Polish.freshnessText(.offline, fetchedAt:snapshot?.fetchedAt) }
        if requiresRelink { return "請先解除目前帳號再連動" }
        if pause == .keychain || pause == .legacy { return "同步已暫停" }
        let kind = freshness(at: now)
        if compact { return Polish.freshnessLabel(kind) }
        return Polish.freshnessText(kind, fetchedAt: snapshot?.fetchedAt)
    }

    private static func durationText(_ seconds: Int) -> String {
        let mins = max(1, (seconds + 59) / 60)
        let h = mins / 60, m = mins % 60
        if h > 0 { return m > 0 ? "\(h) 小時 \(m) 分" : "\(h) 小時" }
        return "\(m) 分"
    }

    func statusLine(at now: Date = Date(), compact: Bool = false) -> String {
        guard linked else {
            if needsCleanup { return "已停止同步，鑰匙圈待清理。請重試清除。" }
            return offline ? "完全離線 · 尚未連動" : "尚未連動 HoYoLAB"
        }
        guard let live = snapshot?.live(at: now) else {
            if offline { return "完全離線 · 尚未取得電量" }
            return fetching ? "正在讀取 HoYoLAB…" : (error ?? "尚未取得電量")
        }
        let percent = compact ? "" : "（\(100 * live.current / live.max)%）"
        let value = (temporary ? "本次 · " : "") + "電量 \(live.current)/\(live.max)\(percent) · "
        let fresh = freshnessLine(at: now, compact: compact)
        if confirmedFull(at: now) {
            return value + "已回滿 · " + fresh
        }
        if live.current >= live.max { return value + "推算已滿，待同步確認 · " + fresh }
        guard let left = live.secondsToFull else { return value + "回滿時間未知 · " + fresh }
        let estimate = value + "約 \(Self.durationText(left))後滿"
        if compact { return estimate + " · " + fresh }
        let fullAt = now.addingTimeInterval(Double(left))
        let style: DateFormatter.Style = Calendar.current.isDateInToday(fullAt) ? .none : .short
        let clock = DateFormatter.localizedString(from: fullAt, dateStyle: style, timeStyle: .short)
        return estimate + "（\(clock)） · " + fresh
    }

    func consumeFullNotice(visible: Bool, at now: Date = Date()) -> Int? {
        guard linked, !offline, !fetching, error == nil, pause == nil, let snap = snapshot else { return nil }
        let live = snap.live(at: now)
        let full = live.current >= live.max
        if !full { wasFull = false; return nil }
        if wasFull == nil { wasFull = snap.current >= snap.max; return nil }
        guard wasFull == false, visible else { return nil }
        guard Polish.mayAnnounceFull(snapshotCurrent: snap.current, snapshotMax: snap.max, liveCurrent: live.current,
                                     freshness: freshness(at: now), alreadyAnnounced: false) else { return nil }
        wasFull = true
        return live.max
    }
}
