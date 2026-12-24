import CoreGraphics
import Foundation

@main
enum ProductTests {
    static func check(_ ok: Bool, _ message: String) {
        if !ok {
            fputs("ERROR: \(message)\n", stderr)
            exit(1)
        }
    }

    static func main() {
        var pass = Product.PassSources(preferenceManual: true, timed: false, rule: true)
        check(Product.effectivePass(pass), "rule and manual both pass")
        check(Product.passAnnotation(pass) == "此 App 仍要求穿透", "manual pass annotation")
        pass = Product.clearManualPass(pass)
        check(!pass.preferenceManual && pass.rule && Product.effectivePass(pass), "clearing manual keeps rule")
        check(Product.passAnnotation(pass) == "此 App 仍要求穿透", "rule remains after manual clear")
        pass.timed = true
        pass = Product.clearTimedPass(pass)
        check(!pass.timed && pass.rule, "timer expiry keeps rule")
        let quiet = Product.StatusInput(modeTitle: "安靜陪伴")
        check(Product.statusSummary(quiet).hasPrefix("安靜陪伴"), "quiet alone is interactive")
        check(Product.MenuControls(quiet).primary.rawValue == "立即收起", "no false pass recovery")
        let ruled = Product.StatusInput(passManual: true, passRule: true)
        check(Product.statusSummary(ruled) == "滑鼠穿透中 · 依 App 規則", "manual pass not cleared by rule")

        var life = Product.LifeSources(preference: true, batteryPause: true, quietPause: false)
        check(!Product.effectiveLife(life), "battery pauses life")
        check(Product.lifeAnnotation(life) == "使用電池，暫停自主動作", "battery annotation")
        life.batteryPause = false
        check(Product.effectiveLife(life) && Product.lifeAnnotation(life).isEmpty, "preference stays checked")

        // Settings and motion must agree even when several pause sources overlap.
        for bits in 0..<1024 {
            func flag(_ index: Int) -> Bool { bits & (1 << index) != 0 }
            let input = Product.LifeSources(preference: !flag(0), batteryPause: flag(1), quietPause: flag(2),
                systemLowPower: flag(3), reducedMotion: flag(4), interactive: !flag(5), responses: !flag(6),
                pass: .init(preferenceManual: flag(7), timed: flag(8), rule: flag(9)))
            check(Product.effectiveLife(input) == (bits == 0), "pause combination \(bits)")
            check(Product.lifeAnnotation(input).isEmpty == (bits == 0 || flag(0)), "explain paused preference")
        }
        var layered = Product.StatusInput(passTimed: true, passMinutesLeft: 5, powerPaused: true,
                                          quiet: true, companionOnly: true, originalScreenMissing: true)
        check(Product.statusSummary(layered) == "滑鼠穿透中 · 剩餘 5 分鐘", "explain blocked interaction first")
        layered.hiddenByAvoidance = true
        check(Product.statusSummary(layered) == "遊戲或全螢幕避讓中", "avoidance before pass")
        layered.hiddenByAvoidance = false
        layered.passTimed = false
        check(Product.statusSummary(layered).contains("原位置已保留"), "display recovery before power")
        layered.originalScreenMissing = false
        check(Product.statusSummary(layered).contains("省電"), "power before quiet")
        layered.powerPaused = false
        check(Product.statusSummary(layered) == "安靜陪伴中", "quiet before desktop privacy")
        layered.quiet = false
        check(Product.statusSummary(layered) == "已停止視窗與程式偵測", "scope of desktop privacy")
        let pending = Product.StatusInput(queuedAction:"接著整理頭髮", passTimed:true)
        let controls = Product.MenuControls(pending)
        check((controls.shortcuts + [controls.visibility]).map(\.rawValue) == ["恢復互動","取消下一個動作","立即收起"], "independent actions")
        let both = Product.passAnnotation(.init(timed:true,rule:true))
        check(both.contains("計時穿透") && both.contains("此 App"), "both pass sources explained")

        let body = CGRect(x: -140, y: 100, width: 120, height: 180)
        for x in [-268, -12] {
            let bar = CGRect(x: x, y: 150, width: 120, height: 32)
            let farX = x < -140 ? bar.minX : bar.maxX
            for y in [body.minY, body.maxY] {
                for i in 0...30 {
                    let t = CGFloat(i) / 30
                    let cursor = CGPoint(x: body.midX + (farX - body.midX) * t, y: y + (bar.midY - y) * t)
                    check(Product.towardToolbar(cursor: cursor, character: body, bar: bar), "diagonal route to end button")
                }
            }
            check(!Product.towardToolbar(cursor: CGPoint(x: farX, y: body.maxY), character: body, bar: bar),
                  "leaving the route dismisses toolbar")
        }
        var hover = Product.HoverMachine()
        var sample = Product.HoverSample(now: 0, allowed: true, nearCharacter: true, onBar: false, towardBar: false)
        check(!Product.updateHover(&hover, sample), "hover waits")
        sample.now = 0.10
        check(!Product.updateHover(&hover, sample), "fast pass does not reveal")
        sample.nearCharacter = false
        sample.now = 0.12
        check(!Product.updateHover(&hover, sample) && hover.phase == .idle, "leaving before delay cancels")
        sample.nearCharacter = true
        sample.now = 1.0
        check(!Product.updateHover(&hover, sample), "delay starts again")
        sample.now = 1.31
        check(Product.updateHover(&hover, sample) && hover.phase == .visible, "reveal after 300ms")
        sample.nearCharacter = false
        sample.towardBar = true
        sample.now = 1.40
        check(Product.updateHover(&hover, sample), "grace triangle keeps toolbar")
        sample.towardBar = false
        sample.now = 1.50
        check(Product.updateHover(&hover, sample) && hover.phase == .dismissing, "hysteresis starts")
        sample.now = 1.60
        check(Product.updateHover(&hover, sample), "still visible during hysteresis")
        sample.now = 1.80
        check(!Product.updateHover(&hover, sample), "dismiss after hysteresis")

        hover = Product.HoverMachine()
        Product.hoverPress(&hover, index: 2)
        check(Product.hoverRelease(&hover, index: 2, inside: false) == -1, "drag out cancels")
        Product.hoverPress(&hover, index: 2)
        check(Product.hoverRelease(&hover, index: 2, inside: true) == 2, "mouseup inside activates")

        var gate = Product.IntroGate(seen: false, characterVisible: false, hiddenByAvoidance: true, hiddenByRule: false, asleep: false)
        check(!Product.canConsumeIntro(gate), "hidden intro is not consumed")
        gate.characterVisible = true
        gate.hiddenByAvoidance = false
        check(Product.canConsumeIntro(gate), "visible intro can be consumed")
        gate.asleep = true
        check(!Product.canConsumeIntro(gate), "sleep blocks intro")

        check(Product.versionLabel(version: "0.7.1") == "德蕾琪娜 3D · 0.7.1", "dynamic version")
        check(Product.versionLabel(version: "1.2.3") == "德蕾琪娜 3D · 1.2.3", "version comes from inputs")
        var info: [String: Any] = ["CFBundleShortVersionString": "0.7.1"]
        let label = Product.versionLabel(version: "0.7.1")
        check(Product.supportVersion(info) == label, "source archive without git")
        info["DereqinaSourceRevision"] = String(repeating: "01234567", count: 5)
        check(Product.supportVersion(info) == label + " · 012345670123", "support identifies exact revision")
        info["DereqinaSourceModified"] = true
        check(Product.supportVersion(info).hasSuffix("012345670123（本機修改）"), "local change is explicit")
        info["DereqinaSourceRevision"] = String(repeating: "/", count: 40)
        check(Product.supportVersion(info) == label, "never display invalid source metadata")
        check(!Product.resetConfirmationText().isEmpty && Product.resetConfirmationText().contains("永遠置頂"), "reset lists pin")
        check(Product.missingScreenMessage() == "原螢幕未連接，移至主螢幕", "actionable missing screen")
        check(Product.loginStatusLabel(.requiresApproval) == "待系統批准", "login approval label")
        var overlap = pending
        overlap.passRule = true
        overlap.originalScreenMissing = true
        check(Product.MenuControls(overlap).shortcuts == [.rules, .cancelQueued], "rule before timer and display")
        overlap.hiddenByApp = true
        check(Product.MenuControls(overlap).shortcuts == [.editRule, .cancelQueued], "edit rule before pass")
        overlap.hiddenManual = true
        let hidden = Product.MenuControls(overlap)
        check(hidden.primary == .show && hidden.shortcuts == [.cancelQueued], "manual reveal keeps queue cancellation")

        var status = Product.StatusInput()
        status.modeTitle = "原地陪伴"
        status.screenName = "主螢幕"
        check(Product.statusSummary(status) == "原地陪伴 · 主螢幕", "default status")
        status.hiddenManual = true
        status.hideMinutesLeft = 15
        check(Product.statusSummary(status) == "已收起 · 15 分鐘後顯示", "timed hide status")
        check(Product.MenuControls(status).primary.rawValue == "顯示角色", "hidden recovery")
        let normal = Product.StatusInput()
        check(Product.MenuControls(normal).primary.rawValue == "立即收起", "normal recovery is hide")
        check(Product.MenuControls(normal).visibility.rawValue == "立即收起", "normal menu keeps hide")
        check(Product.MenuControls(status).visibility.rawValue == "顯示角色", "hidden menu keeps show")

        check(Product.resetConfirmationText().contains("保留 HoYoLAB 連動") && !Product.resetItemList().contains("提醒與電量連動"), "account link survives preference reset")
        print("PASS product tests")
    }
}
