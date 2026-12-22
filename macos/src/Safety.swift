import Foundation
import CoreGraphics

struct HotkeyChord: Equatable {
    var assigned = false
    var key: UInt32 = 0
    var modifiers: UInt32 = 0
    var registered = false
    var conflict = false
    var label = ""
}

enum Safety {
    static let macOption: UInt32 = 1 << 0
    static let macCommand: UInt32 = 1 << 1
    static let macShift: UInt32 = 1 << 2
    static let macControl: UInt32 = 1 << 3

    static func advertised(_ chord: HotkeyChord) -> Bool {
        chord.assigned && chord.registered && !chord.conflict && !chord.label.isEmpty
    }

    static func advertisedLabel(_ chord: HotkeyChord) -> String {
        advertised(chord) ? chord.label : ""
    }

    static func menuTitle(_ base: String, chord: HotkeyChord) -> String {
        let label = advertisedLabel(chord)
        return label.isEmpty ? base : "\(base)（\(label)）"
    }

    static func asciiUpper(_ key: UInt32) -> UInt32 {
        if key >= 97 && key <= 122 { return key - 32 }
        return key
    }

    static func macSystemConflict(key: UInt32, modifiers: UInt32) -> Bool {
        let key = asciiUpper(key)
        let optCmd = macOption | macCommand
        guard modifiers & optCmd == optCmd else { return false }
        // Preferences store character values, not Carbon virtual key codes.
        return key == 68 || key == 72 || key == 77 || key == 87 || key == 81 || key == 32 || key == 27
    }

    static func chordLabel(key: UInt32, modifiers: UInt32) -> String {
        var out = ""
        if modifiers & macControl != 0 { out += "⌃" }
        if modifiers & macOption != 0 { out += "⌥" }
        if modifiers & macShift != 0 { out += "⇧" }
        if modifiers & macCommand != 0 { out += "⌘" }
        let upper = asciiUpper(key)
        if upper > 32 && upper < 127, let scalar = UnicodeScalar(upper) {
            out.append(Character(scalar))
        }
        return out
    }

    struct OverlayDecision {
        var clickThrough = false
        var hideOverlays = false
        var showHoverBar = false
        var hoverIgnoresMouse = true
        var hintIgnoresMouse = true
        var closeIgnoresMouse = true
    }

    static func resolveOverlay(manualPass: Bool, timedPass: Bool, rulePass: Bool,
                               hidden: Bool, hoverEnabled: Bool, interactive: Bool,
                               held: Bool, menuOpen: Bool) -> OverlayDecision {
        var d = OverlayDecision()
        let anyPass = manualPass || timedPass || rulePass
        d.clickThrough = anyPass || hidden || !interactive
        d.hideOverlays = hidden || !interactive
        d.showHoverBar = hoverEnabled && interactive && !hidden && !anyPass && !held && !menuOpen
        d.hoverIgnoresMouse = !d.showHoverBar || d.clickThrough
        d.hintIgnoresMouse = true
        d.closeIgnoresMouse = d.clickThrough || d.hideOverlays
        return d
    }

    struct TitlebarInsets {
        var left: Double = 100
        var right: Double = 40
        var titlebarHeight: Double = 28
        var resizeMargin: Double = 4
    }

    static func titlebarInsets() -> TitlebarInsets { TitlebarInsets() }

    static func seatClearsTitlebar(hipX: Double, boxMinX: Double, boxMaxX: Double, insets: TitlebarInsets = titlebarInsets()) -> Bool {
        hipX >= boxMinX + insets.left && hipX <= boxMaxX - insets.right
    }

    static func titlebarStrip(_ window: CGRect, insets: TitlebarInsets = titlebarInsets()) -> CGRect {
        guard window.width > 0, window.maxY.isFinite else { return .null }
        return CGRect(x: window.minX, y: window.maxY - insets.titlebarHeight, width: window.width,
                      height: insets.titlebarHeight + insets.resizeMargin)
    }

    static func maskUID(_ uid: String) -> String {
        let digits = uid.filter { $0.isNumber }
        let src = digits.isEmpty ? uid : String(digits)
        if src.isEmpty { return "" }
        if src.count <= 4 { return String(repeating: "*", count: src.count) }
        return "••••" + src.suffix(4)
    }

    static func looksSensitive(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("ltoken") || lower.contains("ltuid") || lower.contains("cookie:")
    }

    struct SecretDeleteResult {
        var ok = true
        var missing = false
        var error = ""
    }

    static func interpretSecretDelete(apiSucceeded: Bool, notFound: Bool, detail: String) -> SecretDeleteResult {
        if apiSucceeded || notFound { return SecretDeleteResult(ok: true, missing: notFound, error: "") }
        var message = detail.isEmpty ? "無法刪除登入憑證，請稍後再試。" : detail
        if looksSensitive(message) { message = "無法刪除登入憑證，請稍後再試。" }
        return SecretDeleteResult(ok: false, missing: false, error: message)
    }

    static func staleHoYoLABResponse(ticket: UUID, epoch: UUID, linked: Bool) -> Bool {
        !linked || ticket != epoch
    }

    struct RecoveryState {
        var hidden = false
        var clickThrough = false
        var hoverOff = false
        var menuBarHidden = false
        var manuallyHidden = false
        var rulePass = false
        var hideReason = ""
        var passReason = ""
    }

    static func recoverySummary(_ state: RecoveryState) -> String {
        var parts: [String] = []
        if state.hidden { parts.append(state.hideReason.isEmpty ? "角色目前收起或避讓中" : state.hideReason) }
        if state.clickThrough { parts.append(state.passReason.isEmpty ? "滑鼠穿透生效中" : state.passReason) }
        if state.manuallyHidden && state.clickThrough { parts.append("顯示角色會保留穿透設定") }
        if state.hoverOff { parts.append("懸停工具列已關閉") }
        if state.menuBarHidden { parts.append("選單列圖示可能被隱藏") }
        if parts.isEmpty { return "角色已顯示，滑鼠互動已開啟。" }
        return "目前狀態：" + parts.joined(separator: "；")
    }

    static func canRevealCharacter(_ state: RecoveryState) -> Bool {
        state.hidden && state.manuallyHidden
    }

    static func canRestoreInteraction(_ state: RecoveryState) -> Bool {
        state.clickThrough && !state.rulePass
    }
}
