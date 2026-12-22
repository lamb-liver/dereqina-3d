import Foundation
import CoreGraphics

@main
enum SafetyTests {
    static func check(_ ok: Bool, _ message: String) {
        if !ok {
            fputs("ERROR: \(message)\n", stderr)
            exit(1)
        }
    }

    static func main() {
        let fresh = HotkeyChord()
        check(!fresh.assigned && Safety.advertisedLabel(fresh).isEmpty, "fresh hotkeys unassigned")
        var live = HotkeyChord(assigned: true, key: 75, modifiers: Safety.macOption | Safety.macCommand, registered: true, conflict: false, label: "⌥⌘K")
        check(Safety.advertisedLabel(live) == "⌥⌘K", "advertise registered hotkey")
        live.registered = false
        check(Safety.advertisedLabel(live).isEmpty, "hide unregistered hotkey")
        check(Safety.macSystemConflict(key: 68, modifiers: Safety.macOption | Safety.macCommand), "opt-cmd-d conflict")
        check(Safety.macSystemConflict(key: 72, modifiers: Safety.macOption | Safety.macCommand), "opt-cmd-h conflict")
        check(!Safety.macSystemConflict(key: 75, modifiers: Safety.macOption | Safety.macCommand), "opt-cmd-k allowed")
        check(Safety.menuTitle("持續滑鼠穿透", chord: live) == "持續滑鼠穿透", "menu hides dead shortcut")

        var overlay = Safety.resolveOverlay(manualPass: true, timedPass: false, rulePass: false, hidden: false, hoverEnabled: true, interactive: true, held: false, menuOpen: false)
        check(overlay.clickThrough && !overlay.showHoverBar && overlay.hoverIgnoresMouse && overlay.hintIgnoresMouse, "click-through covers overlays")
        overlay = Safety.resolveOverlay(manualPass: false, timedPass: true, rulePass: false, hidden: false, hoverEnabled: true, interactive: true, held: false, menuOpen: false)
        check(overlay.clickThrough && !overlay.showHoverBar, "timed pass hides hover")
        overlay = Safety.resolveOverlay(manualPass: false, timedPass: false, rulePass: true, hidden: false, hoverEnabled: true, interactive: true, held: false, menuOpen: false)
        check(overlay.clickThrough, "rule pass")
        overlay = Safety.resolveOverlay(manualPass: false, timedPass: false, rulePass: false, hidden: true, hoverEnabled: true, interactive: false, held: false, menuOpen: false)
        check(overlay.hideOverlays && !overlay.showHoverBar, "hidden hides overlays")
        overlay = Safety.resolveOverlay(manualPass: false, timedPass: false, rulePass: false, hidden: false, hoverEnabled: true, interactive: true, held: false, menuOpen: false)
        check(overlay.showHoverBar && !overlay.hoverIgnoresMouse, "interactive hover")

        let insets = Safety.titlebarInsets()
        check(insets.left >= 88 && insets.left <= 100 && insets.right >= 40, "mac titlebar insets")
        check(!Safety.seatClearsTitlebar(hipX: 40, boxMinX: 0, boxMaxX: 800), "traffic light exclusion")
        check(!Safety.seatClearsTitlebar(hipX: 780, boxMinX: 0, boxMaxX: 800), "right control exclusion")
        check(Safety.seatClearsTitlebar(hipX: 200, boxMinX: 0, boxMaxX: 800), "safe seat")
        for top: CGFloat in [-100, 0, 500] {
            let strip = Safety.titlebarStrip(CGRect(x: -50, y: top-200, width: 600, height: 200))
            check(strip.contains(CGPoint(x: 20, y: top-10)), "titlebar on any display")
            check(strip.contains(CGPoint(x: 20, y: top+2)), "resize just above the window")
            check(!strip.contains(CGPoint(x: 20, y: top+5)), "above resize margin")
            check(!strip.contains(CGPoint(x: 20, y: top-29)), "below titlebar")
            check(!strip.contains(CGPoint(x: -51, y: top)), "outside window width")
        }
        check(Safety.titlebarStrip(.zero).isNull, "no protected strip without a window")

        check(Safety.maskUID("130012341234") == "••••1234", "uid mask")
        check(Safety.maskUID("12") == "**", "short uid mask")
        let missing = Safety.interpretSecretDelete(apiSucceeded: false, notFound: true, detail: "locked")
        check(missing.ok && missing.missing, "missing secret is success")
        let locked = Safety.interpretSecretDelete(apiSucceeded: false, notFound: false, detail: "keychain locked")
        check(!locked.ok && !locked.error.isEmpty, "secret delete error")
        let leak = Safety.interpretSecretDelete(apiSucceeded: false, notFound: false, detail: "failed cookie: ltoken_v2=secret")
        check(!Safety.looksSensitive(leak.error) && !leak.error.contains("secret"), "sanitize delete error")
        let epoch = UUID()
        check(Safety.staleHoYoLABResponse(ticket: UUID(), epoch: epoch, linked: true), "stale generation")
        check(Safety.staleHoYoLABResponse(ticket: epoch, epoch: epoch, linked: false), "unlink rejects")
        check(!Safety.staleHoYoLABResponse(ticket: epoch, epoch: epoch, linked: true), "current generation")

        var rec = Safety.RecoveryState()
        rec.hidden = true
        rec.hideReason = "遊戲或全螢幕避讓中，結束後會自動恢復"
        check(!Safety.canRevealCharacter(rec), "avoidance blocks fake reveal")
        check(Safety.recoverySummary(rec).contains("避讓"), "recovery reason")

        rec.manuallyHidden = true
        check(Safety.canRevealCharacter(rec), "manual hide can be ended")
        rec.clickThrough = true
        rec.passReason = "任何規則文字"
        check(Safety.canRestoreInteraction(rec), "manual recovery is independent of translated text")
        rec.rulePass = true
        rec.passReason = ""
        check(!Safety.canRestoreInteraction(rec), "rule remains authoritative without a label")
        print("PASS safety tests")
    }
}
