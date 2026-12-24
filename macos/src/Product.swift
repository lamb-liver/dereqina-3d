import CoreGraphics
import Foundation

enum Product {
    static let hoverDelay = 0.30
    static let dismissHysteresis = 0.22
    static let hoverButtonCount = 4
    static let hoverButtonWidth = 34.0
    static var hoverBarWidth: Double { hoverButtonWidth * Double(hoverButtonCount) + 8 }
    static let hoverBarHeight = 32.0

    static func versionLabel(version: String?) -> String {
        let ver = version.flatMap { $0.isEmpty ? nil : $0 } ?? "0.0.0"
        return "德蕾琪娜 3D · \(ver)"
    }

    static func supportVersion(_ info: [String: Any]) -> String {
        let label = versionLabel(version: info["CFBundleShortVersionString"] as? String)
        guard let revision = info["DereqinaSourceRevision"] as? String,
              [40, 64].contains(revision.utf8.count),
              revision.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return label }
        let modified = info["DereqinaSourceModified"] as? Bool == true ? "（本機修改）" : ""
        return "\(label) · \(revision.prefix(12))\(modified)"
    }

    static func bundleVersionLabel(_ bundle: Bundle = .main) -> String {
        supportVersion(bundle.infoDictionary ?? [:])
    }

    struct PassSources: Equatable {
        var preferenceManual = false
        var timed = false
        var rule = false
    }

    static func effectivePass(_ s: PassSources) -> Bool {
        s.preferenceManual || s.timed || s.rule
    }

    static func clearManualPass(_ s: PassSources) -> PassSources {
        var next = s
        next.preferenceManual = false
        return next
    }

    static func clearTimedPass(_ s: PassSources) -> PassSources {
        var next = s
        next.timed = false
        return next
    }

    static func passAnnotation(_ s: PassSources) -> String {
        if s.rule && s.timed { return "計時穿透尚未結束，且此 App 仍要求穿透" }
        if s.rule { return "此 App 仍要求穿透" }
        if s.timed && !s.preferenceManual { return "計時穿透尚未結束" }
        return ""
    }

    struct LifeSources: Equatable {
        var preference = true
        var batteryPause = false
        var quietPause = false
        var systemLowPower = false
        var reducedMotion = false
        var interactive = true
        var responses = true
        var pass = PassSources()
    }

    static func effectiveLife(_ s: LifeSources) -> Bool {
        s.preference && s.interactive && s.responses && !effectivePass(s.pass) &&
            !s.quietPause && !s.batteryPause && !s.systemLowPower && !s.reducedMotion
    }

    static func lifeAnnotation(_ s: LifeSources) -> String {
        guard s.preference && !effectiveLife(s) else { return "" }
        var reasons = [String]()
        if !s.interactive { reasons.append("收起或避讓中") }
        if s.quietPause { reasons.append("安靜陪伴") }
        if s.pass.preferenceManual { reasons.append("手動穿透") }
        if s.pass.timed { reasons.append("計時穿透") }
        if s.pass.rule { reasons.append("App 規則穿透") }
        if s.systemLowPower { reasons.append("macOS 低耗電模式") }
        if s.batteryPause { reasons.append("使用電池") }
        if s.reducedMotion { reasons.append("減少動態效果") }
        if !s.responses { reasons.append("互動反應已關閉") }
        return reasons.joined(separator: "、") + "，暫停自主動作"
    }

    struct StatusInput {
        var modeTitle = "原地陪伴"
        var screenName = "主螢幕"
        var appName = ""
        var queuedAction = ""
        var hideMinutesLeft = 0
        var hiddenManual = false
        var hiddenByApp = false
        var hiddenByAvoidance = false
        var passManual = false
        var passTimed = false
        var passMinutesLeft = 0
        var passRule = false
        var powerPaused = false
        var quiet = false
        var companionOnly = false
        var originalScreenMissing = false
        var onMainAfterFallback = false
        var perched = false
        var stayOnSill = false
    }

    static func clipScreenName(_ name: String, maxChars: Int = 18) -> String {
        if name.count <= maxChars { return name }
        return String(name.prefix(maxChars - 1)) + "…"
    }

    static func statusSummary(_ input: StatusInput) -> String {
        if input.hiddenManual {
            if input.hideMinutesLeft > 0 { return "已收起 · \(input.hideMinutesLeft) 分鐘後顯示" }
            return "已收起"
        }
        if input.hiddenByApp { return "因 \(input.appName.isEmpty ? "App" : clipScreenName(input.appName)) 暫停顯示" }
        if input.hiddenByAvoidance { return "遊戲或全螢幕避讓中" }
        if input.passRule { return "滑鼠穿透中 · 依 App 規則" }
        if input.passManual { return "滑鼠穿透中 · 手動開啟" }
        if input.passTimed {
            return input.passMinutesLeft > 0 ? "滑鼠穿透中 · 剩餘 \(input.passMinutesLeft) 分鐘" : "滑鼠穿透中"
        }
        if input.onMainAfterFallback || input.originalScreenMissing { return "目前位於主螢幕 · 原位置已保留" }
        if input.powerPaused { return "省電中 · 暫停自主活動" }
        if input.quiet { return "安靜陪伴中" }
        if input.companionOnly { return "已停止視窗與程式偵測" }
        if !input.queuedAction.isEmpty { return input.queuedAction }
        if input.stayOnSill && input.perched { return "留在這個窗沿 · \(clipScreenName(input.screenName))" }
        return "\(input.modeTitle) · \(clipScreenName(input.screenName))"
    }

    enum MenuCommand: String {
        case show = "顯示角色"
        case hide = "立即收起"
        case editRule = "編輯此規則…"
        case rules = "查看生效規則…"
        case restoreInteraction = "恢復互動"
        case cancelQueued = "取消下一個動作"
        case place = "移到此螢幕"
    }

    struct MenuControls {
        let visibility: MenuCommand
        private(set) var shortcuts: [MenuCommand] = []
        var primary: MenuCommand { visibility == .show ? .show : (shortcuts.first ?? visibility) }

        init(_ input: StatusInput) {
            visibility = input.hiddenManual ? .show : .hide
            let pending = !input.queuedAction.isEmpty
            if !input.hiddenManual {
                if input.hiddenByApp { shortcuts.append(.editRule) }
                else if input.hiddenByAvoidance || input.passRule { shortcuts.append(.rules) }
                else if input.passManual || input.passTimed { shortcuts.append(.restoreInteraction) }
                else if !pending && (input.originalScreenMissing || input.onMainAfterFallback) { shortcuts.append(.place) }
            }
            if pending { shortcuts.append(.cancelQueued) }
        }
    }

    static func missingScreenMessage() -> String { "原螢幕未連接，移至主螢幕" }

    enum HoverPhase { case idle, waiting, visible, dismissing }

    struct HoverMachine {
        var phase: HoverPhase = .idle
        var waitUntil: Double = 0
        var hideAt: Double = 0
        var pressed: Int = -1
    }

    struct HoverSample {
        var now: Double = 0
        var allowed = false
        var nearCharacter = false
        var onBar = false
        var towardBar = false
    }

    static func hoverVisible(_ machine: HoverMachine) -> Bool {
        machine.phase == .visible || machine.phase == .dismissing
    }

    static func updateHover(_ machine: inout HoverMachine, _ sample: HoverSample) -> Bool {
        if !sample.allowed {
            machine = HoverMachine()
            return false
        }
        let engaged = sample.nearCharacter || sample.onBar || (hoverVisible(machine) && sample.towardBar)
        if engaged {
            machine.hideAt = 0
            if machine.phase == .visible || machine.phase == .dismissing {
                machine.phase = .visible
                return true
            }
            if machine.phase == .idle {
                machine.phase = .waiting
                machine.waitUntil = sample.now + hoverDelay
                return false
            }
            if machine.phase == .waiting {
                if sample.now >= machine.waitUntil {
                    machine.phase = .visible
                    return true
                }
                return false
            }
        }
        if machine.phase == .waiting {
            machine.phase = .idle
            machine.waitUntil = 0
            return false
        }
        if machine.phase == .visible {
            machine.phase = .dismissing
            machine.hideAt = sample.now + dismissHysteresis
            return true
        }
        if machine.phase == .dismissing {
            if sample.now >= machine.hideAt {
                machine = HoverMachine()
                return false
            }
            return true
        }
        return false
    }

    static func hoverPress(_ machine: inout HoverMachine, index: Int) {
        machine.pressed = index
    }

    static func hoverRelease(_ machine: inout HoverMachine, index: Int, inside: Bool) -> Int {
        let pressed = machine.pressed
        machine.pressed = -1
        if !inside || pressed < 0 || pressed != index { return -1 }
        return pressed
    }

    // A straight path between any point on the character and any button stays
    // inside a rectangle interpolated between the two frames for some t in 0...1.
    static func towardToolbar(cursor: CGPoint, character: CGRect, bar: CGRect) -> Bool {
        var lower: CGFloat = 0
        var upper: CGFloat = 1
        func insideEdge(_ start: CGFloat, _ end: CGFloat, _ point: CGFloat) -> Bool {
            let distance = point + 8 - start
            let delta = end - start
            if delta == 0 { return distance >= 0 }
            if delta > 0 { upper = min(upper, distance / delta) }
            else { lower = max(lower, distance / delta) }
            return lower <= upper
        }
        return insideEdge(character.minX, bar.minX, cursor.x)
            && insideEdge(-character.maxX, -bar.maxX, -cursor.x)
            && insideEdge(character.minY, bar.minY, cursor.y)
            && insideEdge(-character.maxY, -bar.maxY, -cursor.y)
    }

    struct IntroGate {
        var seen = false
        var characterVisible = false
        var hiddenByAvoidance = false
        var hiddenByRule = false
        var asleep = false
    }

    static func canConsumeIntro(_ gate: IntroGate) -> Bool {
        !gate.seen && gate.characterVisible && !gate.hiddenByAvoidance && !gate.hiddenByRule && !gate.asleep
    }

    static func introHintText(menuBar: Bool) -> String {
        menuBar
            ? "選單在螢幕頂端狀態列 · 拖曳可放上窗沿 · 可從選單立即收起"
            : "選單在系統匣 · 拖曳可放上窗沿 · 可從選單立即收起"
    }

    enum LoginKind { case enabled, disabled, requiresApproval, failed }

    static func loginStatusLabel(_ kind: LoginKind, detail: String = "") -> String {
        switch kind {
        case .enabled: return "已啟用"
        case .disabled: return "未啟用"
        case .requiresApproval: return "待系統批准"
        case .failed: return detail.isEmpty ? "失敗" : "失敗 · \(detail)"
        }
    }

    static func resetItemList() -> [String] {
        ["陪伴模式", "永遠置頂", "持續滑鼠穿透", "跟隨所有桌面", "目前螢幕的尺寸（角色可操作時）與固定位置",
         "靠近游標", "自己找窗沿", "自主動作、觸摸與注視", "浮動工具列", "減少動態效果偏好", "快捷鍵",
         "App 避讓規則", "手動提醒"]
    }

    static func resetConfirmationText() -> String {
        "將重設以下設定：" + resetItemList().joined(separator: "、") + "。保留 HoYoLAB 連動、熟悉度與其他螢幕尺寸。此動作無法復原。"
    }
}
