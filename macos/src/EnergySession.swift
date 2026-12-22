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
        var remove: (String) -> Safety.SecretDeleteResult = { PetKeychain.delete($0) }
    }
    private struct Credentials: Codable {
        let role, server, id, token: String
    }
    static let account = "session.v1"
    private static let formatKey = "pet.hoyolab.combined"
    private static let pauseKey = "pet.hoyolab.paused"
    private static let legacyConsent = "pet.hoyolab.legacyApproved"
    private static let cleanupKey = "pet.hoyolab.cleanup"
    enum Pause: String { case keychain, expired, legacy, missingCredentials }
    var requiresRelink: Bool { pause == .expired || pause == .missingCredentials }
    private(set) var pause: Pause?
    private(set) var temporary = false
    var unlinkTitle: String { temporary ? "結束本次連動" : "解除 HoYoLAB 連動" }
    private var credentials: Credentials?
    var needsCleanup: Bool { defaults.bool(forKey: Self.cleanupKey) }
    var retryTitle: String {
        switch pause {
        case .expired, .missingCredentials: return "重新連動 HoYoLAB…"
        case .legacy: return "授權舊版鑰匙圈並同步…"
        case .keychain: return "授權並繼續同步…"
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
    private(set) var linked: Bool
    private(set) var snapshot: EnergySnapshot?
    private(set) var vitality: (Int, Int)?
    private(set) var cardSign: Bool?
    private(set) var videoStore: String?
    private(set) var error: String?
    private(set) var fetching = false
    var updated: (() -> Void)?
    var maskedRole: String { Safety.maskUID(role) }

    init(defaults: UserDefaults = PetRuntime.defaults, store: Store = Store(), fetch: @escaping Fetch = HoYoLABZZZ.fetch) {
        self.defaults = defaults
        self.store = store
        self.fetch = fetch
        role = defaults.string(forKey: "pet.hoyolab.role") ?? ""
        server = defaults.string(forKey: "pet.hoyolab.server") ?? "prod_gf_jp"
        linked = defaults.bool(forKey: "pet.hoyolab.enabled") && !role.isEmpty
        if linked {
            if let value = defaults.string(forKey: Self.pauseKey), let reason = Pause(rawValue: value) {
                pause = reason
                switch reason {
                case .expired: error = ZZZNoteError.notLoggedIn.localizedDescription
                case .missingCredentials: error = "找不到可用的連動資料，請重新連動 HoYoLAB。"
                case .keychain, .legacy: error = "鑰匙圈同步已暫停，請手動授權。"
                }
            } else if !defaults.bool(forKey: Self.formatKey) && !defaults.bool(forKey: Self.legacyConsent) {
                pause = .legacy
                error = "舊版連動已暫停，請手動授權或重新連動。"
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

    private func reset(clearSaved: Bool = true) {
        credentials = nil
        pause = nil
        temporary = false
        generation = UUID()
        cancelRefresh?()
        cancelRefresh = nil
        fetching = false
        nextPoll = .distantPast
        snapshot = nil
        wasFull = nil
        error = nil
        vitality = nil
        cardSign = nil
        videoStore = nil
        guard clearSaved else { return }
        defaults.removeObject(forKey: Self.pauseKey)
        defaults.removeObject(forKey: Self.legacyConsent)
        defaults.removeObject(forKey: Self.cacheKey)
        // Never migrate unscoped values from earlier versions.
        for key in ["current", "max", "restore", "fetchedAt"] {
            defaults.removeObject(forKey: "pet.hoyolab." + key)
        }
    }

    func verify(role: String, server: String, id: String, token: String,
                completion: @escaping (Result<ZZZNote, Error>) -> Void) -> () -> Void {
        fetch(role, server, id, token, completion)
    }

    var confirmedFull: Bool {
        guard linked, !fetching, error == nil, pause == nil, let value = snapshot,
              value.current >= value.max else { return false }
        return [.synced, .estimating].contains(freshness())
    }

    // The form calls this only after a successful verification. One item prevents
    // mixed account/token pairs if Keychain denies the write or the app exits.
    func link(role: String, server: String, id: String, token: String, verified: ZZZNote? = nil, remember: Bool = true) throws {
        guard !role.isEmpty, !server.isEmpty,
              let (uid, secret) = HoYoLABZZZ.credentials(id: id, token: token) else { throw PetKeychain.Failure.invalid }
        let pair = Credentials(role: role, server: ZZZServer.saved(server), id: uid, token: secret)
        if remember {
            try store.write(Self.account, String(decoding: try JSONEncoder().encode(pair), as: UTF8.self))
        }
        reset(clearSaved: remember)
        temporary = !remember
        credentials = pair
        self.role = role
        self.server = pair.server
        linked = true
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

    @discardableResult
    func unlink() -> Safety.SecretDeleteResult {
        let sessionOnly = temporary
        reset(clearSaved: !sessionOnly)
        linked = false
        role = ""
        if sessionOnly { return Safety.SecretDeleteResult() }
        for key in ["enabled", "role", "server", "combined"] { defaults.removeObject(forKey: "pet.hoyolab." + key) }
        defaults.set(true, forKey: Self.cleanupKey)
        for key in [Self.account, HoYoLABZZZ.ltokenAccount, HoYoLABZZZ.ltuidAccount] {
            let result = store.remove(key)
            if !result.ok {
                error = "鑰匙圈待清理。" + result.error
                return result
            }
        }
        defaults.removeObject(forKey: Self.cleanupKey)
        return Safety.SecretDeleteResult()
    }

    private func loadCredentials(interactive: Bool) throws -> Credentials {
        if let credentials { return credentials }
        let pair: Credentials
        if defaults.bool(forKey: Self.formatKey) {
            let raw = try store.read(Self.account, interactive)
            guard let saved = try? JSONDecoder().decode(Credentials.self, from: Data(raw.utf8)),
                  saved.role == role, saved.server == server else { throw PetKeychain.Failure.invalid }
            pair = saved
        } else {
            guard interactive || defaults.bool(forKey: Self.legacyConsent) else { throw PetKeychain.Failure.status(errSecInteractionNotAllowed) }
            let id = try store.read(HoYoLABZZZ.ltuidAccount, interactive)
            let token = try store.read(HoYoLABZZZ.ltokenAccount, interactive)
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
            if !defaults.bool(forKey: Self.formatKey) { defaults.set(true, forKey: Self.legacyConsent) }
            defaults.set(try? JSONEncoder().encode(value), forKey: Self.cacheKey)
        }
    }

    // Force bypasses time throttling only. No timer, wake or reminder grants UI access.
    func refresh(force: Bool = false, userInitiated: Bool = false) {
        guard linked, !fetching, !requiresRelink, (pause == nil || userInitiated),
              force || userInitiated || Date() >= nextPoll else { return }
        fetching = true
        nextPoll = Date(timeIntervalSinceNow: 600)
        let pair: Credentials
        do {
            pair = try loadCredentials(interactive: userInitiated)
        } catch {
            fetching = false
            switch error {
            case PetKeychain.Failure.invalid, PetKeychain.Failure.status(errSecItemNotFound):
                suspend(.missingCredentials, error.localizedDescription)
            default:
                suspend(.keychain, (error as? PetKeychain.Failure)?.localizedDescription ?? "鑰匙圈暫時無法使用。")
            }
            updated?()
            return
        }
        pause = nil
        if !temporary { defaults.removeObject(forKey: Self.pauseKey) }
        error = nil
        let ticket = generation
        cancelRefresh = fetch(role, server, pair.id, pair.token) { [weak self] result in
            guard let self, !Safety.staleHoYoLABResponse(ticket: ticket, epoch: self.generation, linked: self.linked) else { return }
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
    }

    func freshness(at now: Date = Date()) -> Polish.EnergyFreshness {
        let auth = pause == .expired
        let offline = error != nil && !auth
        return Polish.classifyFreshness(linked: linked, fetching: fetching, hasSnapshot: snapshot != nil,
                                        authExpired: auth, offline: offline,
                                        fetchedAt: snapshot?.fetchedAt.timeIntervalSince1970 ?? 0,
                                        now: now.timeIntervalSince1970)
    }

    func freshnessLine(at now: Date = Date(), compact: Bool = false) -> String {
        if pause == .missingCredentials { return "請重新連動 HoYoLAB" }
        if pause == .keychain || pause == .legacy { return "待鑰匙圈授權" }
        let kind = freshness(at: now)
        if compact { return Polish.freshnessLabel(kind) }
        return Polish.freshnessText(kind, fetchedAt: snapshot?.fetchedAt)
    }

    func consumeFullNotice(visible: Bool, at now: Date = Date()) -> Int? {
        guard linked, !fetching, error == nil, pause == nil, let snap = snapshot else { return nil }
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
