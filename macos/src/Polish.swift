import Foundation

enum Polish {
    static let dragThreshold = 3.0
    static let lowDropHeight = 4.0
    static let flightBlendLo = 96.0
    static let flightBlendHi = 124.0
    static let maxFrameDt = 0.13 // accommodate normal 8 Hz ticks and scheduling jitter
    static let staleEnergySeconds = 15.0 * 60
    static let staleReminderSeconds = 30.0 * 60
    static let energyMax = 240
    static let energyMinutesPerPoint = 6

    static func clampFrameDt(_ elapsed: Double) -> Double {
        if !(elapsed > 0) || !elapsed.isFinite { return 0 }
        return min(elapsed, maxFrameDt)
    }

    static func walkClip(_ clip: String) -> Bool {
        ["start", "walk", "stop", "rightstart", "rightwalk", "rightstop"].contains(clip)
    }

    static func opposingWalkFacing(prevFlip: Bool, nextFlip: Bool, prevClip: String, nextClip: String) -> Bool {
        guard walkClip(prevClip), walkClip(nextClip) else { return false }
        // Dedicated right-facing frames and mirrored base frames both encode direction.
        return (prevClip.hasPrefix("right") != prevFlip) != (nextClip.hasPrefix("right") != nextFlip)
    }

    static func allowCrossfade(prevFlip: Bool, nextFlip: Bool, prevClip: String, nextClip: String,
                               instantImpact: Bool, reduceMotion: Bool) -> Bool {
        _ = reduceMotion
        if instantImpact { return false }
        if opposingWalkFacing(prevFlip: prevFlip, nextFlip: nextFlip, prevClip: prevClip, nextClip: nextClip) { return false }
        return true
    }

    static func seatedClip(_ clip: String) -> Bool {
        ["sit", "perch", "rise", "swing", "seatpat", "seattilt", "settle", "flight"].contains(clip)
    }

    static func largePoseChange(prevClip: String, nextClip: String) -> Bool {
        if prevClip == nextClip { return false }
        if walkClip(prevClip) || walkClip(nextClip) { return true }
        if seatedClip(prevClip) != seatedClip(nextClip) { return true }
        if prevClip == "stretch" || nextClip == "stretch" || prevClip == "rise" || nextClip == "rise" { return true }
        // tuck is rendered 15 degrees off idle. A long blend shows two heads.
        if prevClip == "tuck" || nextClip == "tuck" { return true }
        return false
    }

    static func dissimilarPose(_ maskDiff: Double) -> Bool {
        maskDiff > 0.008
    }

    struct LandingCurve {
        var impact = 0.0, crouch = 0.0, squash = 0.0, flightBlend = 0.0
        var skipDrop = false
    }

    static func landingCurve(height: Double, impactSpeed: Double, scale: Double) -> LandingCurve {
        var out = LandingCurve()
        let size = min(1.5, max(0.75, scale))
        let h = max(0, height)
        if h <= lowDropHeight {
            out.skipDrop = true
            return out
        }
        let heightU = min(1, max(0, (h / size - lowDropHeight) / 56.0))
        let speedU = min(1, max(0, abs(impactSpeed) / (780.0 * size)))
        let u = 0.62 * heightU + 0.38 * speedU
        out.impact = u * u * (3 - 2 * u)
        out.crouch = 0.04 + 0.16 * out.impact
        out.squash = 0.018 + 0.122 * out.impact
        let span = max(1.0, (flightBlendHi - flightBlendLo) * size)
        let blend = min(1, max(0, (h - flightBlendLo * size) / span))
        out.flightBlend = blend * blend * (3 - 2 * blend)
        return out
    }

    static func reduceMotionActive(userPreference: Bool, systemPreference: Bool) -> Bool {
        userPreference || systemPreference
    }

    enum ActionPriority: Int { case protection = 0, drag, landing, user, autonomous }

    struct ActionQueue {
        var pending: String?
        var pendingPriority: ActionPriority = .autonomous
        mutating func clear() { pending = nil; pendingPriority = .autonomous }
        mutating func offer(_ clip: String, priority: ActionPriority, busy: ActionPriority) -> Bool {
            if clip.isEmpty || priority.rawValue > busy.rawValue { return false }
            pending = clip
            pendingPriority = priority
            return true
        }
        mutating func take() -> String? {
            let out = pending
            clear()
            return out
        }
    }

    static func quietAllowsUserClick(quiet: Bool, interactive: Bool, passThrough: Bool) -> Bool {
        _ = quiet
        return interactive && !passThrough
    }

    static func flyByTooFast(_ cursorSpeed: Double) -> Bool { cursorSpeed > 420 }

    static func pettingAllowed(enabled: Bool, buttonsDown: Bool, draggingExternal: Bool, cursorSpeed: Double, dwell: Double) -> Bool {
        enabled && !buttonsDown && !draggingExternal && !flyByTooFast(cursorSpeed) && dwell >= 0.18
    }

    static func approachAllowed(enabled: Bool, buttonsDown: Bool, draggingExternal: Bool, cursorSpeed: Double) -> Bool {
        enabled && !buttonsDown && !draggingExternal && !flyByTooFast(cursorSpeed)
    }

    static func approachStopX(cursorX: Double, panelMidX: Double, panelW: Double, areaMin: Double, areaMax: Double) -> Double {
        let gap = max(panelW * 0.94, 28)
        let target = cursorX < panelMidX ? cursorX + gap : cursorX - gap
        return min(max(areaMin, target - panelW * 0.5), max(areaMin, areaMax - panelW))
    }

    static func dragExceeded(dx: Double, dy: Double) -> Bool { hypot(dx, dy) > dragThreshold }

    struct GrabAnchor {
        var x = 0.0, y = 0.0, panelW = 144.0, panelH = 156.0
    }

    static func rescaleGrab(_ grab: GrabAnchor, newW: Double, newH: Double) -> GrabAnchor {
        var next = grab
        guard grab.panelW > 1, grab.panelH > 1 else { return grab }
        next.x *= newW / grab.panelW
        next.y *= newH / grab.panelH
        next.panelW = newW
        next.panelH = newH
        return next
    }

    struct VisibilitySources {
        var asleep = false, manualHide = false, appHide = false, avoidance = false
    }
    struct PassLayer { var manual = false, timed = false, rule = false }
    struct AutonomySources {
        var preference = true, quiet = false, batterySaver = false, reduceMotion = false
    }
    struct RuleOutputs { var visible = true, clickThrough = false, autonomous = true }

    static func resolveRules(_ vis: VisibilitySources, _ pass: PassLayer, _ life: AutonomySources) -> RuleOutputs {
        var out = RuleOutputs()
        out.visible = !(vis.asleep || vis.manualHide || vis.appHide || vis.avoidance)
        out.clickThrough = pass.manual || pass.timed || pass.rule
        out.autonomous = life.preference && !life.quiet && !life.batterySaver && !life.reduceMotion && out.visible
        return out
    }

    static func reminderTitle(_ kind: String) -> String {
        switch kind {
        case "rest": return "休息一下"
        case "water": return "喝口水"
        case "zzzBattery": return "絕區零電量回滿"
        default: return kind
        }
    }

    static func reminderReplacePrompt(kind: String, clock: String, newKind: String, newClock: String) -> String {
        "目前的「\(reminderTitle(kind))」預定於 \(clock) 提醒。要改為 \(newClock) 的「\(reminderTitle(newKind))」嗎？"
    }

    enum ReminderDecision { case schedule, confirmReplace, reject }

    static func reminderDecision(alreadyActive: Bool, userConfirmedReplace: Bool) -> ReminderDecision {
        if !alreadyActive { return .schedule }
        return userConfirmedReplace ? .schedule : .confirmReplace
    }

    enum MissedReminder { case deliverOnce, skipStale, hold, refreshEnergyFirst }

    static func missedReminderPolicy(kind: String, overdueSeconds: Double, blocked: Bool, alreadyDelivered: Bool) -> MissedReminder {
        if alreadyDelivered { return .skipStale }
        if blocked { return .hold }
        if kind == "zzzBattery" { return .refreshEnergyFirst }
        if (kind == "rest" || kind == "water") && overdueSeconds > staleReminderSeconds { return .skipStale }
        return .deliverOnce
    }

    struct ManualEnergyCheck {
        var ok = false, cancelled = false, current = 0
        var minutesToFull = 0.0
        var error = ""
        var assumption = "上限 240、每 6 分鐘 +1"
        var estimate = ""
    }

    static func validateManualEnergy(_ raw: String, cancelled: Bool) -> ManualEnergyCheck {
        var out = ManualEnergyCheck()
        if cancelled {
            out.cancelled = true
            out.error = "已取消，原本的電量提醒保持不變。"
            return out
        }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { out.error = "請輸入目前電量。"; return out }
        guard let value = Int(text) else { out.error = "請輸入整數電量。"; return out }
        if value < 0 { out.error = "電量不能是負數。"; return out }
        if value > energyMax { out.error = "電量不能超過 240。"; return out }
        if value >= energyMax { out.error = "電量已滿，不必再設回滿提醒。"; return out }
        out.ok = true
        out.current = value
        out.minutesToFull = Double((energyMax - value) * energyMinutesPerPoint)
        out.estimate = "約 \(Int(out.minutesToFull)) 分後滿"
        return out
    }

    enum EnergyFreshness { case firstLoad, synced, estimating, stale, offline, authExpired }

    static func freshnessLabel(_ kind: EnergyFreshness) -> String {
        switch kind {
        case .firstLoad: return "首次載入"
        case .synced: return "已同步"
        case .estimating: return "推算中"
        case .stale: return "資料過期"
        case .offline: return "離線"
        case .authExpired: return "登入失效"
        }
    }

    static func classifyFreshness(linked: Bool, fetching: Bool, hasSnapshot: Bool, authExpired: Bool,
                                  offline: Bool, fetchedAt: Double, now: Double) -> EnergyFreshness {
        if !linked { return .firstLoad }
        if authExpired { return .authExpired }
        if !hasSnapshot { return fetching ? .firstLoad : (offline ? .offline : .firstLoad) }
        let age = max(0, now - fetchedAt)
        if offline { return .offline }
        if age > staleEnergySeconds { return .stale }
        if age > 90 { return .estimating }
        return .synced
    }

    static func freshnessText(_ kind: EnergyFreshness, fetchedAt: Date?) -> String {
        guard let fetchedAt else { return freshnessLabel(kind) }
        let style: DateFormatter.Style = Calendar.current.isDateInToday(fetchedAt) ? .none : .short
        let time = DateFormatter.localizedString(from: fetchedAt, dateStyle: style, timeStyle: .short)
        if kind == .synced { return "已同步（\(time)）" }
        return "\(freshnessLabel(kind)) · 上次同步 \(time)"
    }

    static func mayAnnounceFull(snapshotCurrent: Int, snapshotMax: Int, liveCurrent: Int,
                                freshness: EnergyFreshness, alreadyAnnounced: Bool) -> Bool {
        if alreadyAnnounced { return false }
        if liveCurrent < snapshotMax { return false }
        if snapshotCurrent >= snapshotMax { return freshness == .synced || freshness == .estimating }
        return false
    }

    static func packPathSafe(_ path: String) -> Bool {
        if path.isEmpty || path.contains("\0") { return false }
        return !path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).contains("..")
    }

    static func packFallbackMessage(_ detail: String) -> String {
        var out = "無法載入外部影格包"
        if !detail.isEmpty { out += "：\(detail)" }
        out += "。已保留目前角色，可回到內建素材。"
        return out
    }
}
