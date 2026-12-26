// This suite uses real timer deadlines and Date(timeIntervalSinceNow:).
PetRuntime.now = { Date() }
// Exercise the asynchronous scan on an unobstructed desktop with isolated preferences.
p.avoidFullscreen = false
p.panel.alphaValue = 0
p.panel.ignoresMouseEvents = true
p.move(to: display, fraction: 0.5)
// Exercise AppKit event handlers directly, without sending clicks to other apps.
func verifyPointerControls() {
    let seen = "pet.seenIntroHint"
    p.panel.orderFrontRegardless()
    p.maybeShowIntroHint()
    check(!prefs.bool(forKey: seen), "no intro before the hint window exists")
    p.setupDiscoverabilityChrome()
    p.shielded = true
    p.maybeShowIntroHint()
    check(!prefs.bool(forKey: seen), "avoidance defers first use")
    p.shielded = false
    p.maybeShowIntroHint()
    let intro = Product.introHintText(menuBar: true)
    check(prefs.bool(forKey: seen) && p.hintView?.text == intro && p.hintPanel?.isVisible == true, "first visible intro")
    p.hideHoverChrome()
    p.maybeShowIntroHint()
    check(p.hintPanel?.isVisible == false, "no repeated intro")
    p.panel.orderOut(nil)
    p.replayIntroHint()
    check(p.introReplayPending && !prefs.bool(forKey: seen), "hidden replay waits")
    p.panel.orderFrontRegardless()
    let long = String(repeating: "長提示", count: 150)
    p.showHint(long, glyph: .warning, seconds: 5)
    p.maybeShowIntroHint()
    check(p.introReplayPending && area.contains(p.hintPanel!.frame) &&
          p.hintView?.accessibilityValue() as? String == long, "keep current warning and full accessible text")
    p.hideHoverChrome()
    p.maybeShowIntroHint()
    check(!p.introReplayPending && prefs.bool(forKey: seen) && p.hintView?.text == intro, "pending replay shown")
    p.hideHoverChrome()
    print("PASS first use, deferred replay and accessible long hints")
    p.showCloseButton = true
    p.closePanel.alphaValue = 0
    p.panel.orderFrontRegardless()
    p.syncMenu()
    let bar = p.hoverBar!, hp = p.hoverPanel!
    let center = CGPoint(x: p.panel.frame.midX, y: p.panel.frame.midY)
    mockCursor = center
    var time = PetRuntime.uptime()
    func reveal() {
        time += 1
        p.updateHoverChrome(cursor: center, now: time)
        p.updateHoverChrome(cursor: center, now: time + 0.4)
        check(hp.isVisible && !hp.ignoresMouseEvents, "toolbar responds after dwell")
    }
    func event(_ type: NSEvent.EventType, _ y: CGFloat, _ dx: CGFloat = 0) -> NSEvent {
        let x = 4 + PetHoverBarView.buttonWidth * 1.5 + dx
        return NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [],
            timestamp: time, windowNumber: hp.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1)!
    }
    let mid = bar.bounds.midY
    func opensMenu(_ source: String, _ action: () -> Void) {
        let holder = NSHashTable<NSMenu>.weakObjects()
        let observer = NotificationCenter.default.addObserver(forName:NSMenu.didBeginTrackingNotification,
                object:nil, queue:nil) { note in
            guard let menu = note.object as? NSMenu, menu.item(withTitle:"設定…") != nil else { return }
            holder.add(menu)
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let timeout = Date().addingTimeInterval(3)
        var opened = false
        let stop = Timer(timeInterval:0.04,repeats:true) { _ in
            check(Date() < timeout, "menu tracking timeout: " + source)
            guard let m = holder.anyObject else { return }
            opened = p.menuOpen && m.item(withTitle:"互動")?.submenu?.item(withTitle:"打招呼") != nil
            m.cancelTrackingWithoutAnimation()
        }
        RunLoop.main.add(stop, forMode: .eventTracking)
        action()
        stop.invalidate()
        check(opened && !p.menuOpen && p.held == nil, "native menu and release: " + source)
    }
    check(p.view.isAccessibilityEnabled() && p.view.accessibilityRole() == .menuButton, "pet menu is discoverable")
    opensMenu("right click") {
        let evt = NSEvent.mouseEvent(with:.rightMouseDown, location:p.panel.convertPoint(fromScreen:center),
            modifierFlags:[], timestamp:time, windowNumber:p.panel.windowNumber,context:nil,
            eventNumber:1,clickCount:1,pressure:1)!
        p.view.rightMouseDown(with:evt)
    }
    opensMenu("Control click") {
        let evt = NSEvent.mouseEvent(with:.leftMouseDown, location:p.panel.convertPoint(fromScreen:center),
            modifierFlags:[.control], timestamp:time, windowNumber:p.panel.windowNumber,context:nil,
            eventNumber:2,clickCount:1,pressure:1)!
        p.view.mouseDown(with:evt)
    }
    opensMenu("accessibility") { check(p.view.accessibilityPerformShowMenu(),"show pet menu") }
    reveal()
    let controls = bar.accessibilityChildren() as! [NSAccessibilityElement]
    check(controls.map { $0.accessibilityLabel() ?? "" } == ["選單","滑鼠穿透","立即收起","結束德蕾琪娜 3D"],"four accessible commands")
    check(controls.allSatisfy { $0.accessibilityRole() == .button && $0.isAccessibilityEnabled() }, "toolbar enabled")
    opensMenu("toolbar") { check(controls[0].accessibilityPerformPress(), "press first button") }
    check(!controls[1].accessibilityPerformPress(), "hidden button cannot run")
    reveal()
    check(controls[1].accessibilityPerformPress() && p.passThrough, "accessible pass-through")
    check(!p.view.accessibilityPerformShowMenu() && !controls[1].accessibilityPerformPress(), "pass-through rejects menu and stale button")
    p.toggleLockClickThrough()
    print("PASS native menus from right click, Control click, accessible character and toolbar, pass-through guard")
    let originalButtons = PetRuntime.buttons
    PetRuntime.buttons = { 1 }
    p.updateHoverChrome(cursor: center, now: time)
    p.updateHoverChrome(cursor: center, now: time + 0.5)
    check(!hp.isVisible && hp.ignoresMouseEvents, "external drag cannot reveal toolbar")
    PetRuntime.buttons = originalButtons
    reveal()
    for (dx, y) in [(CGFloat(0), -4), (0, bar.bounds.maxY + 4), (PetHoverBarView.buttonWidth, mid)] {
        bar.mouseDown(with: event(.leftMouseDown, mid))
        bar.mouseDragged(with: event(.leftMouseDragged, y, dx))
        bar.mouseUp(with: event(.leftMouseUp, y, dx))
        check(!p.passThrough, "release outside toolbar button cancels")
    }
    func expectPass(_ source: String) {
        check(p.passThrough && p.panel.ignoresMouseEvents && hp.ignoresMouseEvents &&
              p.closePanel.ignoresMouseEvents && p.hintPanel?.ignoresMouseEvents == true,
              "immediate pass on all surfaces: " + source)
        check(!hp.isVisible && !p.closePanel.isVisible, "controls withdrawn: " + source)
        p.grab(center)
        check(p.held == nil, "late mouse-down rejected: " + source)
        for i in 1...30 {
            time += 0.05
            let cursor = i.isMultiple(of: 2) ? center : p.panel.frame.origin
            p.updateHoverChrome(cursor: cursor, now: time)
            check(!p.updateHit(at: cursor) && hp.ignoresMouseEvents && !hp.isVisible &&
                  p.closePanel.ignoresMouseEvents, "pass sustained: " + source)
        }
    }
    bar.mouseDown(with: event(.leftMouseDown, mid))
    PetRuntime.buttons = { 1 }
    p.updateHoverChrome(cursor: CGPoint(x: hp.frame.midX, y: hp.frame.midY), now: time + 0.6)
    PetRuntime.buttons = originalButtons
    bar.mouseUp(with: event(.leftMouseUp, mid))
    expectPass("manual")
    check(p.hintView?.text.contains("懸停") == false, "pass hint only lists usable controls")
    p.toggleLockClickThrough()
    check(!p.passThrough && !p.closePanel.ignoresMouseEvents && p.closePanel.isVisible, "close button restored")
    reveal()
    bar.mouseDown(with: event(.leftMouseDown, mid))
    p.temporaryPass()
    expectPass("timed")
    p.applyForegroundRule(.quiet, name: "test")
    p.endTemporaryPass()
    expectPass("rule remains")
    p.applyForegroundRule(.automatic, name: nil)
    reveal()
    bar.mouseUp(with: event(.leftMouseUp, mid))
    check(!p.passThrough, "stale release after pass cannot toggle it again")
    p.applyForegroundRule(.quiet, name: "test")
    expectPass("rule alone")
    p.applyForegroundRule(.automatic, name: nil)
    reveal()
    let away = CGPoint(x: -9000, y: -9000)
    p.updateHoverChrome(cursor: away, now: time + 1)
    p.updateHoverChrome(cursor: away, now: time + 2)
    check(hp.ignoresMouseEvents, "fading toolbar is immediately click-through")
    p.hideHoverChrome()
    mockCursor = away
    p.showCloseButton = false
    p.syncMenu()
    // Force the side placement while seated on a nearly screen-high window.
    let originalWindows = PetRuntime.windows
    for width in PetSizes.presets {
        p.move(to:display, fraction:0.5)
        p.requestWidth(width)
        let top = area.maxY - p.panelSize.height * (1-CGFloat(p.pack.manifest.seatYFrac)) - 8
        let box = CGRect(x:area.midX-340, y:top-220, width:680, height:220)
        PetRuntime.windows = { _ in [(CGWindowID(120),box)] }
        check(p.tryPerch(at: CGPoint(x:box.midX,y:top)), "near-top seat")
        let head = CGPoint(x:p.panel.frame.midX, y:p.panel.frame.maxY-24)
        time += 5
        p.updateHoverChrome(cursor:head, now:time)
        p.updateHoverChrome(cursor:head, now:time+0.4)
        check(hp.isVisible && area.contains(hp.frame) &&
              !hp.frame.intersects(Safety.titlebarStrip(box)), "side toolbar clear of titlebar")
        let end = CGPoint(x: hp.frame.maxX - 10, y: hp.frame.maxY - 2)
        time += 0.4
        for step in 1...40 {
            let t = CGFloat(step) / 40
            time += 0.05
            let point = CGPoint(x: head.x + (end.x - head.x) * t, y: head.y + (end.y - head.y) * t)
            p.updateHoverChrome(cursor: point, now: time)
            check(!hp.ignoresMouseEvents, "slow diagonal to side toolbar")
        }
        p.updateHoverChrome(cursor: end, now: time + 1)
        check(!hp.ignoresMouseEvents, "hold on far edge")
        check(PetRuntime.buttons() == 0 && !p.panel.isKeyWindow && !hp.isKeyWindow, "hover does not claim focus")
        p.hideHoverChrome()
    }
    PetRuntime.windows = originalWindows
    p.move(to:display, fraction:0.5)
    p.requestWidth(144)
    print("PASS side toolbar clear of window controls at four sizes")
    p.panel.orderOut(nil)
    print("PASS toolbar bounds, stale releases, manual, timed, rule pass and fade-out")
}
verifyPointerControls()

func drain(_ duration: Double, until condition: () -> Bool = { false }) {
    let limit = Date(timeIntervalSinceNow: duration)
    while !condition() && Date() < limit {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
    }
}
func expectVisible() {
    let start = CACurrentMediaTime()
    drain(1) { p.panel.isVisible }
    check(p.panel.isVisible && p.shielded == false && p.snoozeUntil == nil, "manual reveal without game cooldown")
    print("reveal ms", Int((CACurrentMediaTime() - start) * 1000))
}
// Exercise the same NSAlert used by Finder reopen, including disabled actions.
func reopen(_ action: String, reveal: Bool, restore: Bool) {
    var clicked = false
    let limit = Date(timeIntervalSinceNow: 3)
    func buttons(_ view: NSView) -> [NSButton] {
        (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons)
    }
    let timer = Timer(timeInterval: 0.05, repeats: true) { timer in
        check(Date() < limit, "recovery alert timeout")
        guard let root = NSApp.modalWindow?.contentView else { return }
        let controls = buttons(root)
        check(controls.first { $0.title == "顯示角色" }?.isEnabled == reveal, "reveal availability")
        check(controls.first { $0.title == "恢復互動" }?.isEnabled == restore, "restore availability")
        guard let button = controls.first(where: { $0.title == action && $0.isEnabled }) else {
            fatalError("missing recovery action")
        }
        timer.invalidate()
        let activeDialog = NSApp.modalWindow
        p.handleRelaunchRecovery()
        check(NSApp.modalWindow === activeDialog, "repeated reopen keeps a single dialog")
        clicked = true
        button.performClick(nil)
    }
    RunLoop.main.add(timer, forMode: .modalPanel)
    check(!p.applicationShouldHandleReopen(NSApp, hasVisibleWindows:p.panel.isVisible) && clicked,
          "reopen shows usable recovery dialog")
}
// Recovery must be usable even when no status item, toolbar or key is available.
p.toggleHoverChrome()
check(!p.hoverChromeEnabled && !p.globalHotkeysEnabled && p.statusItem == nil, "no other control entry")
p.toggleHideShow()
check(!p.panel.isVisible && p.timer == nil, "hide stops tick")
check(Safety.canRevealCharacter(p.currentRecoveryState()), "relaunch must allow revealing a manually hidden pet")
reopen("顯示角色", reveal:true, restore:false)
expectVisible()
let timedHide = NSMenuItem()
timedHide.tag = 10
p.temporaryPass()
p.hideFor(timedHide)
check(!p.panel.isVisible && p.currentRecoveryState().hideReason.contains("計時"), "timed hide")
check(Safety.recoverySummary(p.currentRecoveryState()).contains("保留穿透設定"), "explain independent controls")
reopen("顯示角色", reveal:true, restore:true)
expectVisible()
check(p.passThrough && p.panel.ignoresMouseEvents, "revealing does not cancel temporary pass")
reopen("恢復互動", reveal:false, restore:true)
check(!p.passThrough && p.temporaryUntil == nil, "restore cancels temporary pass")
p.toggleLockClickThrough()
p.applyForegroundRule(.quiet, name:"Test")
let combined = p.currentRecoveryState()
check(!Safety.canRestoreInteraction(combined) && combined.passReason.contains("Test") &&
      combined.passReason.contains("手動"), "show both pass sources")
reopen("關閉", reveal:false, restore:false)
p.recoverInteraction()
check(p.lockClickThrough && p.passThrough, "rule cannot silently clear manual pass")
p.applyForegroundRule(.automatic, name:nil)
reopen("恢復互動", reveal:false, restore:true)
check(!p.passThrough && !p.hoverChromeEnabled, "manual pass recovers without changing toolbar")
p.toggleHoverChrome()
print("PASS reopen dialog, manual and timed hide, pass-through and overlapping rules")
func verifyHeldReminder() {
    let due = LocalReminder(kind: .rest, fireAt: Date(timeIntervalSinceNow: -12))
    p.emotesEnabled = false
    p.activeReminder = due
    due.save(prefs)
    p.toggleHideShow()
    let saved = LocalReminder.load(prefs)
    check(p.shielded == true && p.activeReminder == due && saved?.kind == due.kind &&
          abs(saved?.fireAt.timeIntervalSince(due.fireAt) ?? 1) < 0.001,
          "hide at deadline keeps reminder across restart")
    check(p.activityTimer == nil, "no repeated deadline while hidden")
    p.activeReminder = saved
    p.toggleHideShow()
    expectVisible()
    check(p.activeReminder == nil && LocalReminder.load(prefs) == nil && p.reminderInspectLine() == due.kind.banner,
          "once after display scan, even with emotes disabled")
    let menu = NSMenu()
    p.populate(menu, context:false)
    let reminderMenu = menu.item(withTitle:"提醒")?.submenu
    check(reminderMenu?.items.contains(where: { $0.title.contains(due.kind.banner) }) == true,
          "delivered notice is readable in the reminder menu")
    p.checkReminders(now:PetRuntime.uptime()+61)
    check(p.reminderInspectLine() == nil,"banner expires once")
    p.activeReminder = LocalReminder(kind:.water, fireAt:Date(timeIntervalSinceNow:-1900))
    p.checkReminders(now:PetRuntime.uptime()+62)
    check(p.activeReminder == nil && p.reminderInspectLine() == nil,"stale water is skipped without residual banner")
    p.emotesEnabled = true
    print("PASS reminder held through hide, delivered after reveal, stale water skipped")
}
verifyHeldReminder()
for _ in 0..<50 {
    p.hotkeyToggleHide()
    p.toggleSnooze()
    // The pending completion may never cancel this newer hide.
    p.hotkeyToggleHide()
    drain(0.025)
    check(p.snoozeUntil == .distantFuture && !p.panel.isVisible && p.timer == nil, "latest hide wins")
    p.toggleSnooze()
    expectVisible()
}
p.toggleHideShow()
p.snoozeUntil = Date.distantPast
p.refreshActivity()
expectVisible()
p.applyProtection(true, now: 10)
check(!Safety.canRevealCharacter(p.currentRecoveryState()), "automatic avoidance cannot be bypassed")
p.recoverShowCharacter()
check(!p.panel.isVisible, "blocked display remains hidden")
p.applyProtection(false, now: 10.1)
check(!p.panel.isVisible, "automatic avoidance still has cooldown")
p.applyProtection(false, now: 12.2)
check(p.panel.isVisible, "automatic avoidance recovers")
p.toggleHideShow()
print("PASS manual and timed reveal, 50 rapid reversals, automatic avoidance cooldown")

// Count calls only. No real foreground app, window list or title is read here.
func verifyDesktopChecks() {
    let front = PetRuntime.frontApp, scan = PetRuntime.activityWindows, windows = PetRuntime.windows
    defer { PetRuntime.frontApp = front; PetRuntime.activityWindows = scan; PetRuntime.windows = windows }
    var apps = 0, lists = 0
    PetRuntime.frontApp = { apps += 1; return nil }
    PetRuntime.activityWindows = { lists += 1; return [] as NSArray }
    PetRuntime.windows = { _ in [] } // Use the synchronous test path.
    p.refreshActivity()
    check(apps == 0 && lists == 0 && p.timer == nil, "manual hide skips foreground and geometry checks")
    p.toggleSnooze()
    check(!p.avoidFullscreen && apps > 0 && lists > 0, "game routing still checks with fullscreen avoidance off")
    p.toggleHideShow()
    print("PASS manual hide and fullscreen preference have distinct desktop privacy effects")
}
verifyDesktopChecks()

// Queue a desktop change before the previous scan can return to the main run loop.
func verifyRoutingDuringWake() {
    let original = PetRuntime.activityWindows
    defer { PetRuntime.activityWindows = original }
    func notify(_ name: Notification.Name) { p.applicationsChanged(Notification(name: name)) }
    func withdrawn() -> Bool {
        !p.panel.isVisible && !p.closePanel.isVisible && p.hoverPanel?.isVisible == false &&
            p.hintPanel?.isVisible == false && p.timer == nil
    }
    let clear: () -> CFArray? = { [] as NSArray }
    PetRuntime.activityWindows = clear
    p.toggleSnooze()
    expectVisible()
    p.showCloseButton = true
    p.syncMenu()
    p.startTemporaryPass(until: Date(timeIntervalSinceNow: 0.1))
    check(p.hintPanel?.isVisible == true && p.passThrough, "temporary pass hint before sleep")
    p.refreshActivity()
    notify(NSWorkspace.screensDidSleepNotification)
    check(withdrawn() && p.activityTimer == nil, "sleep withdraws all panels and timers")
    let due = LocalReminder(kind: .rest, fireAt: Date(timeIntervalSinceNow: -1))
    p.activeReminder = due
    due.save(prefs)
    drain(0.15)
    check(withdrawn() && p.activeReminder == due && p.activityTimer == nil, "pre-sleep scan discarded")
    notify(NSWorkspace.didWakeNotification)
    drain(0.05)
    check(withdrawn() && p.activeReminder == due, "system wake alone does not deliver reminders")
    notify(NSWorkspace.screensDidWakeNotification)
    expectVisible()
    check(!p.passThrough && p.temporaryUntil == nil && p.activeReminder == nil &&
          p.reminderInspectLine() == due.kind.banner, "expire pass and deliver due reminder after wake")
    p.checkReminders(now: PetRuntime.uptime()+61)
    p.showCloseButton = false
    p.toggleHideShow()
    p.activeReminder = due
    due.save(prefs)
    p.toggleSnooze()
    // An unavailable current snapshot must take precedence over the stale clear one.
    PetRuntime.activityWindows = { nil }
    for _ in 0..<10 { notify(NSWorkspace.activeSpaceDidChangeNotification) }
    drain(0.4) { p.activityTimer != nil }
    check(p.activityTimer != nil && withdrawn() && p.activeReminder == due,
          "a superseded scan cannot reveal the pet or consume a reminder")
    PetRuntime.activityWindows = clear
    p.refreshActivity()
    expectVisible()
    check(p.activeReminder == nil && p.reminderInspectLine() == due.kind.banner, "delivery on fresh clear scan")
    p.toggleHideShow()
    print("PASS sleep, system wake, display wake, pass expiry and stale Space scans")
}
verifyRoutingDuringWake()

// Use a running app's identity only. All windows and rules below are isolated fixtures.
func verifySleepingRules() {
    guard let owner = NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.finder").first,
          let id = owner.bundleIdentifier else { print("SKIP sleeping rules without Finder"); return }
    let original = PetRuntime.activityWindows, front = PetRuntime.frontApp
    defer { PetRuntime.activityWindows = original; PetRuntime.frontApp = front }
    PetRuntime.frontApp = { owner }
    let screens = NSScreen.screens
    let rows = screens.enumerated().map { i, screen -> NSDictionary in
        let box = CGRect(x: screen.frame.minX, y: screens[0].frame.maxY-screen.frame.maxY,
                         width: screen.frame.width, height: screen.frame.height)
        return [kCGWindowOwnerPID: owner.processIdentifier, kCGWindowNumber: 100+i,
                kCGWindowBounds: box.dictionaryRepresentation, kCGWindowIsOnscreen: true,
                kCGWindowLayer: 0] as NSDictionary
    }
    p.avoidFullscreen = true
    // The foreground PID can change before the activation notification arrives.
    PetRuntime.frontApp = { nil }
    PetRuntime.activityWindows = { [] as NSArray }
    p.toggleSnooze()
    PetRuntime.frontApp = { owner }
    PetRuntime.activityWindows = { rows as NSArray }
    drain(1) { p.activityTimer != nil }
    check(p.activityTimer != nil && !p.panel.isVisible, "foreground PID invalidates a stale clear scan")
    p.hideFor(timedHide)
    p.applicationsChanged(Notification(name: NSWorkspace.screensDidSleepNotification))
    p.snoozeUntil = .distantPast
    p.setRule(id, .hide)
    p.applicationsChanged(Notification(name: NSWorkspace.screensDidWakeNotification))
    check(p.foregroundRule == .hide && !p.panel.isVisible && p.snoozeUntil == nil,
          "rule added during sleep outlasts timed hide")
    let previousTimer = p.activityTimer
    p.setRule(id, .automatic)
    drain(1) { p.activityTimer !== previousTimer }
    check(p.activityTimer !== previousTimer && !p.panel.isVisible && p.shielded == true &&
          p.foregroundRule == .automatic,
          "full-screen presentation outlasts removed rule")
    if screens.count > 1 {
        PetRuntime.activityWindows = { [rows[0]] as NSArray }
        p.refreshActivity()
        drain(1) { p.refuge != nil }
        check(p.panel.isVisible && p.screen != screens[0] && p.refuge != nil && p.panel.ignoresMouseEvents,
              "rest only on an unprotected display")
        p.showHint("test", glyph: .info, seconds: 1)
        check(p.hintPanel?.isVisible == false && !p.closePanel.isVisible, "rest suppresses overlays")
    }
    PetRuntime.activityWindows = { [] as NSArray }
    p.refreshActivity()
    drain(1) { p.clearSince != nil }
    check(!p.status.interactive && p.clearSince != nil, "automatic cooldown after presentation")
    drain(3.5) { p.status.interactive }
    check(p.status.interactive && p.panel.isVisible && p.screen == display, "return to original display")
    p.toggleHideShow()
    print("PASS timed hide, rule changes during sleep, presentation, cooldown and return on", screens.count, "displays")
}
verifySleepingRules()

// Use real AppKit screens, but simulate the connected list and desktop notifications.
func verifyDisplayRecovery() {
    let connected = NSScreen.screens
    guard connected.count >= 2 else { print("SKIP disconnect cases need two screens"); return }
    let a = connected[0], b = connected[1]
    let originalScreens = PetRuntime.screens, originalScan = PetRuntime.activityWindows
    let originalFront = PetRuntime.frontApp, originalWindows = PetRuntime.windows
    defer {
        PetRuntime.screens = originalScreens
        PetRuntime.activityWindows = originalScan
        PetRuntime.frontApp = originalFront
        PetRuntime.windows = originalWindows
    }
    PetRuntime.frontApp = { nil }
    PetRuntime.activityWindows = { [] as NSArray }
    PetRuntime.windows = { _ in [] }
    PetRuntime.screens = { [a,b] }
    p.toggleSnooze()
    check(p.status.interactive, "clear desktop")
    p.move(to:a, fraction:0.25)
    p.requestWidth(108)
    p.rememberPosition()
    p.move(to:a, fraction:0.73)
    p.selectDisplayKey(p.screenKey(b)!)
    p.requestWidth(216)
    let saved = PositionMemory.load(prefs)
    check(saved.fixed?.key == p.screenKey(a) && saved.recent?.key == p.screenKey(b), "distinct placement records")
    let home = CGPoint(x:b.visibleFrame.midX,y:b.visibleFrame.midY)
    p.grab(CGPoint(x:p.panel.frame.midX, y:p.panel.frame.midY))
    p.drag(home)
    check(p.dragged, "drag before disconnect")
    PetRuntime.screens = { [a] }
    p.displayChanged()
    p.release(clicks:1, at:home)
    check(p.screen == a && p.panel.isVisible && a.visibleFrame.contains(p.panel.frame) &&
          p.widthPt == 108 && p.originalScreenMissing && p.held == nil && !p.dragged,
          "losing the dragged screen puts the character on the remaining screen")
    check(abs(p.horizontalFraction()-0.73)<0.001 && PositionMemory.load(prefs) == saved,
          "fallback preserves both records and horizontal fraction")
    p.grab(CGPoint(x:p.panel.frame.midX, y:p.panel.frame.midY))
    p.drag(CGPoint(x:a.visibleFrame.midX, y:a.visibleFrame.midY))
    let grab = p.held, frame = p.panel.frame
    PetRuntime.screens = { [b,a] }
    p.displayChanged()
    check(p.screen == a && p.widthPt == 108 && p.held == grab && p.dragged && p.panel.frame == frame &&
          !p.originalScreenMissing && PositionMemory.load(prefs) == saved,
          "reconnect and primary swap preserve ongoing drag")
    p.drag(home)
    check(p.screen == b && p.widthPt == 216 && abs(p.panel.frame.midX-home.x) <= 1, "drag continues onto reconnected screen")
    PetRuntime.screens = { [a,b] }
    p.displayChanged()
    p.release(clicks:1, at:home)
    check(PositionMemory.load(prefs).fixed == saved.fixed, "release leaves fixed position intact")
    p.restoreHome()
    check(p.screen == a && abs(p.horizontalFraction()-(saved.fixed?.fraction ?? -1))<0.001 && !p.originalScreenMissing, "explicit recall")
    print("PASS simulated disconnect, reattach, primary swap, release and bookmark on physical screens")

    let stored = PositionMemory.load(prefs)
    p.move(to:a, fraction:0.62)
    prefs.set([p.screenKey(b)!:[1.8,0.5]], forKey:"gameSeats")
    p.showCloseButton = true
    p.syncMenu()
    p.showHint("test", glyph:.info, seconds:2)
    check(p.closePanel.isVisible && p.hintPanel?.isVisible == true, "visible before protection")
    p.restOnDisplay(b, now:10)
    check(p.panel.isVisible && p.panel.ignoresMouseEvents && b.visibleFrame.contains(p.panel.frame) &&
          !p.closePanel.isVisible && p.hintPanel?.isVisible == false && p.hoverPanel?.isVisible == false,
          "bad saved refuge cannot spill onto protected screen, overlays withdrawn immediately")
    p.rememberPosition()
    p.place()
    check(PositionMemory.load(prefs) == stored, "refuge cannot update placement")
    p.applyProtection(true, now:11)
    p.restOnDisplay(a, now:12)
    p.restOnDisplay(b, now:13)
    p.applyProtection(false, now:14)
    p.applyProtection(false, now:15.99)
    check(p.screen == b && !p.status.interactive, "last refuge retained during cooldown")
    p.applyProtection(false, now:16)
    check(p.screen == a && p.widthPt == 108 && abs(p.horizontalFraction()-0.62)<0.001 &&
          PositionMemory.load(prefs) == stored, "return to pre-refuge location, not recent or bookmark")
    p.move(to:a, fraction:0.4)
    for i in 17...26 { p.applyProtection(false, now:Double(i)) }
    check(abs(p.horizontalFraction()-0.4)<0.001, "clear scans cannot replay return")
    print("PASS overlapping refuge, hide and cooldown, single return without overwriting position")

    // Withhold a real asynchronous scan until both the monitor list and Space change.
    PetRuntime.windows = nil
    let gate = DispatchSemaphore(value:0)
    PetRuntime.activityWindows = { _ = gate.wait(timeout:.now()+2); return [] as NSArray }
    p.syncMenu()
    p.showHint("test", glyph:.info, seconds:2)
    p.displayChanged()
    check(!p.panel.isVisible && !p.closePanel.isVisible && p.hintPanel?.isVisible == false,
          "old desktop hidden before asynchronous display scan")
    PetRuntime.activityWindows = { nil }
    p.applicationsChanged(Notification(name:NSWorkspace.activeSpaceDidChangeNotification))
    gate.signal()
    drain(1) { p.shielded == true }
    check(p.shielded == true && !p.panel.isVisible, "late clear scan cannot reveal after a Space change")
    PetRuntime.activityWindows = { [] as NSArray }
    p.refreshActivity()
    drain(1) { p.clearSince != nil }
    check(!p.panel.isVisible && p.clearSince != nil, "fresh scan observes protection cooldown")
    p.applyProtection(false, now:p.clearSince!+2.1)
    check(p.panel.isVisible && p.screen == a, "safe return after Space change")
    p.toggleHideShow()
    print("PASS pending display scan, Space supersession and safe recovery")
}
verifyDisplayRecovery()

func verifyPrivacyDuringScan() {
    let original = PetRuntime.activityWindows, front = PetRuntime.frontApp, windows = PetRuntime.windows
    defer { PetRuntime.activityWindows = original; PetRuntime.frontApp = front; PetRuntime.windows = windows }
    let started = DispatchSemaphore(value:0), release = DispatchSemaphore(value:0)
    var reads = 0
    PetRuntime.windows = nil
    PetRuntime.frontApp = { reads += 1; return nil }
    PetRuntime.activityWindows = {
        started.signal()
        _ = release.wait(timeout:.now()+3)
        return nil // A stale failure must not hide the character.
    }
    if p.snoozeUntil != nil { p.toggleSnooze() } else { p.refreshActivity() }
    check(started.wait(timeout:.now()+1) == .success, "privacy test has a pending scan")
    p.toggleCompanionOnly()
    let count = reads
    release.signal()
    drain(0.15)
    check(p.panel.isVisible && reads == count, "late scan cannot read foreground or hide pet")
    PetRuntime.activityWindows = { [] as NSArray }
    p.toggleCompanionOnly()
    drain(0.2)
    check(p.panel.isVisible && reads > count, "fresh scan after privacy ends")
    // Restore routing before the old request finishes. The fresh result must be the only one applied.
    PetRuntime.activityWindows = {
        started.signal()
        _ = release.wait(timeout:.now()+3)
        return nil
    }
    p.refreshActivity()
    check(started.wait(timeout:.now()+1) == .success, "second pending scan")
    p.toggleCompanionOnly()
    PetRuntime.activityWindows = { [] as NSArray }
    p.toggleCompanionOnly()
    let resumed = reads
    release.signal()
    drain(1) { reads >= resumed + 2 }
    check(reads == resumed + 2 && p.panel.isVisible && p.clearSince == nil, "only the new scan can recheck foreground and route")
    print("PASS companion-only mode discards in-flight results, including rapid on/off")
}
verifyPrivacyDuringScan()
