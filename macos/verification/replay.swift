// Only the controller's simulated clock advances. No key events, window scans,
// login items or preferences from the running app are used.
func replayController() {
    var time = 1000.0
    let day = Date(timeIntervalSince1970: 1_700_049_600)
    PetRuntime.uptime = { time }
    PetRuntime.now = { day.addingTimeInterval(time - 1000) }
    PetRuntime.calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    var draw = 0
    let fractions = [0.25, 0.75, 0.125, 0.625, 0.375, 0.875]
    PetRuntime.random = { bounds in
        defer { draw += 1 }
        let fraction = fractions[draw % fractions.count]
        return bounds.lowerBound + fraction * (bounds.upperBound - bounds.lowerBound)
    }
    PetRuntime.randomIndex = { count in count - 1 }
    PetRuntime.screens = { [display] }
    p.panel.alphaValue = 0
    p.panel.ignoresMouseEvents = true
    p.panel.orderFrontRegardless()
    defer { p.panel.orderOut(nil) }
    p.move(to: display, fraction: 0.5)
    // Use integer points relative to the visible area even on odd-sized screens.
    p.position.x.round(.down)
    p.panel.setFrameOrigin(p.position)
    let origin = p.position
    p.previousTime = time
    p.approachCursor = false
    p.seekSill = false
    func record(_ event: String) {
        let x = Int(((p.position.x - origin.x) * 100).rounded())
        let y = Int(((p.position.y - origin.y) * 100).rounded())
        let status = p.currentStatusInput()
        let visibility = [p.panel.isVisible, p.status.interactive, p.passThrough, p.shielded == true, status.passTimed, status.passRule]
            .map { $0 ? "1" : "0" }.joined()
        let shown = p.view.sample.map { "\($0.clip.spec.id):\($0.index)" } ?? "-"
        print("TRACE", event, Int(((time-1000)*1000).rounded()), draw, p.state.rawValue, p.activeClipID,
              shown, x, y, p.widthPt, p.queuedAction ?? "-", visibility, Product.MenuControls(status).primary.rawValue)
    }
    func step(_ frames: Int, _ label: String, hz: Double = 30) {
        for _ in 0..<frames {
            time += 1 / hz
            p.tick()
        }
        record(label)
    }

    p.setMode(.stay)
    p.nextLifeAt = time
    step(1, "autonomous")
    p.triggerAction("greeting")
    p.triggerAction("look")
    record("replace-queue")
    step(49, "during-action", hz: 15)
    step(52, "next-action", hz: 15)
    step(48, "settled", hz: 8)
    p.setMode(.free)
    p.nextLifeAt = .infinity
    p.nextVisitAt = .infinity
    p.chooseTarget(in: area)
    step(26, "start-walk")
    step(33, "walk")
    p.triggerAction("tuck")
    record("brake")
    step(47, "after-brake")
    p.setMode(.stay)
    p.move(to: display, fraction: 0.5)
    p.position = origin
    p.panel.setFrameOrigin(origin)
    let hand = CGPoint(x: p.panel.frame.midX, y: p.panel.frame.midY)
    let high = CGPoint(x: hand.x + 24, y: hand.y + 180)
    p.grab(hand)
    p.drag(high)
    step(5, "drag")
    p.release(clicks: 1, at: high)
    p.triggerAction("nuzzle")
    record("drop")
    step(8, "fall")
    step(32, "land")
    step(75, "rest")
    let box = CGRect(x: origin.x + 72 - 200, y: area.minY + 50, width: 400, height: 140)
    mockWindows = [(42, box)]
    check(p.tryPerch(at: CGPoint(x: box.midX, y: box.maxY)), "replay window")
    step(40, "sit")
    step(45, "perch")
    p.kickFeet()
    step(18, "swing")
    p.triggerAction("greeting")
    record("rise")
    step(73, "leave-window")
    step(45, "floor")
    p.requestWidth(180)
    record("resize")
    p.rememberPosition()
    p.move(to: display, fraction: 0.25)
    p.restoreHome()
    record("recall")
    p.requestWidth(144)
    p.temporaryPass()
    p.applyForegroundRule(.quiet, name: "Replay")
    record("two-pass-sources")
    p.expirePass(at: PetRuntime.now().addingTimeInterval(601))
    record("rule-only")
    p.applyForegroundRule(.automatic, name: nil)
    p.applyProtection(true, now: time)
    record("hidden")
    p.applyProtection(false, now: time)
    time += 2.1
    p.applyProtection(false, now: time)
    record("restored")
}
replayController()

func checkScheduling() {
    let now = Date(timeIntervalSince1970: 0)
    func delay(_ snooze: Date?, reminder: Double? = nil, pass: Double? = nil) -> Double? {
        CompanionSchedule.activityDelay(now: now, snooze: snooze, reminder: reminder.map(now.addingTimeInterval),
                                        temporaryPass: pass.map(now.addingTimeInterval))
    }
    check(delay(nil) == 1 && delay(.distantFuture) == nil, "poll only while visible")
    check(delay(.distantFuture, reminder: -1) == nil, "due reminder waits for reveal")
    check(delay(.distantFuture, reminder: 90, pass: 20) == 20, "earliest deadline")
    check(delay(now.addingTimeInterval(121)) == 1 && delay(now) == 0.05, "countdown boundary")
    let drop = DropPlan(cause: .release, height: 180, scale: 1, downward: 0, start: 31)
    func hz(_ state: PetState, low: Bool = false, at time: Double = 0, active: Bool = false,
            rest: Double? = nil) -> Double {
        CompanionSchedule.frameRate(state: state, lowPower: low, held: false, interactive: active,
                                    drop: drop, time: time, actionFPS: 15, restFPS: rest)
    }
    check(hz(.idle, low: true, active: true) == 8 && hz(.idle, rest: 10) == 10, "power and quiet")
    check(hz(.action) == 15 && hz(.action, active: true) == 30, "active sampling")
    check(hz(.hopping, low: true) == 24 && hz(.falling) == 30, "airborne sampling")
    check(hz(.landing, low: true, at: drop.contactTime + drop.compression) == 20, "recovery sampling")
    check(PetState.action.route(repeating: true, seated: false, hopping: false) == .ignore, "no restart")
    check(PetState.rising.route(repeating: false, seated: true, hopping: false) == .queue, "rise before seat")
    check(PetState.hopping.route(repeating: false, seated: false, hopping: true) == .drop, "interrupt hop")
    let stretch = p.pack.clip("stretch").spec
    func frame(_ time: Double) -> (Int, Bool) {
        CompanionSchedule.sample(stretch, time: time, phase: 0, stretchLimit: 10)
    }
    check(frame(10 / stretch.fps + 0.16) == (10, false), "hold last usable frame")
    check(frame(15 / stretch.fps + 0.32) == (5, false), "reverse")
    check(frame(20 / stretch.fps + 0.33) == (0, true), "stretch complete")
    let idle = p.pack.clip("idle").spec
    check(CompanionSchedule.sample(idle, time: idle.duration, phase: 2, stretchLimit: nil) == (2, false),
          "loop returns to phase")
}

func checkPreferences() {
    // Use the harness's private domain after completing the controller trace.
    prefs.removePersistentDomain(forName: domain)
    check(DesktopFlag.reduceMotion.stored(in: prefs) == nil, "missing motion override")
    check(DesktopFlag.pinned.read(prefs) && !DesktopFlag.lockClickThrough.read(prefs), "fresh desktop")
    prefs.set(false, forKey: "pet.explore")
    DesktopFlag.seekSill.save(true, to: prefs)
    check(!DesktopFlag.approachCursor.read(prefs) && DesktopFlag.seekSill.read(prefs), "legacy split")
    prefs.set(true, forKey: "quietCompanion")
    check(CompanionMode.load(prefs) == .quiet, "legacy mode")
    CompanionMode.stay.save(prefs)
    check(CompanionMode.load(prefs) == .stay && !prefs.bool(forKey: "quietCompanion"), "mode round trip")
    prefs.set(["Game"], forKey: "extraGameIDs")
    check(AppRule.load(prefs) == ["game": .rest], "legacy rule")
    AppRule.save([:], to: prefs)
    check(AppRule.load(prefs).isEmpty && prefs.stringArray(forKey: "extraGameIDs") == ["Game"],
          "explicit reset takes precedence and preserves legacy record")
}
checkScheduling()
checkPreferences()
