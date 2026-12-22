// WindowServer selects the target. All generated events stay inside this test process.
private final class InputCounter: NSView {
    var clicks = 0, rightClicks = 0, scrolls = 0, selections = 0, zooms = 0
    var counts: [Int] { [clicks, rightClicks, scrolls, selections, zooms] }
    private var anchor: CGPoint?
    private var dragged = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        anchor = event.locationInWindow
        dragged = false
    }
    override func mouseDragged(with event: NSEvent) {
        if let anchor, anchor != event.locationInWindow { dragged = true }
    }
    override func mouseUp(with event: NSEvent) {
        guard anchor != nil else { return }
        if dragged { selections += 1 } else { clicks += 1 }
        anchor = nil
    }
    override func rightMouseDown(with event: NSEvent) { rightClicks += 1 }
    override func scrollWheel(with event: NSEvent) {
        guard event.scrollingDeltaY != 0 else { return }
        if event.modifierFlags.contains(.command) { zooms += 1 } else { scrolls += 1 }
    }
}

func runDesktopChecks() {
    app.finishLaunching()
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    let host = panel(NSSize(width:560, height:460))
    host.hidesOnDeactivate = false
    host.level = .floating
    host.alphaValue = 0.12
    host.setFrameOrigin(CGPoint(x:area.midX-280,y:area.midY-230))
    let counter = InputCounter(frame:host.contentView!.bounds)
    host.contentView = counter
    host.orderFrontRegardless()
    prefs.set(true, forKey:"pet.seenIntroHint")
    p.setupDiscoverabilityChrome()
    p.setMode(.stay)
    p.closePanel.contentView = PetCloseButton(title:"Test",target:nil,action:nil)
    p.showCloseButton = true
    p.panel.orderFrontRegardless()
    defer {
        p.hideHoverChrome()
        p.panel.orderOut(nil)
        p.closePanel.orderOut(nil)
        host.orderOut(nil)
    }
    func center(_ w:NSWindow) -> CGPoint { CGPoint(x:w.frame.midX,y:w.frame.midY) }
    func target(_ point:CGPoint) -> Int {
        NSWindow.windowNumber(at:point, belowWindowWithWindowNumber:0)
    }
    func requireTarget(_ point:CGPoint, _ window:NSWindow) {
        // WindowServer commits changes asynchronously. No animation tick is run here.
        let deadline = Date(timeIntervalSinceNow:0.3)
        while target(point) != window.windowNumber && Date() < deadline {
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.002))
        }
        check(target(point) == window.windowNumber, "unexpected window at \(point), expected \(window.windowNumber), got \(target(point)), visible \(window.isVisible), ignored \(window.ignoresMouseEvents)")
    }
    func move(_ point:CGPoint) {
        mockCursor = point
        let event = NSEvent.mouseEvent(with:.mouseMoved,location:p.panel.convertPoint(fromScreen:point),
            modifierFlags:[],timestamp:PetRuntime.uptime(),windowNumber:p.panel.windowNumber,
            context:nil,eventNumber:1,clickCount:0,pressure:0)!
        p.panel.sendEvent(event)
    }
    let box = CGRect(x:area.midX-240,y:area.midY-230,width:480,height:230)
    for width in PetSizes.presets {
        p.move(to:display,fraction:0.5)
        p.requestWidth(width)
        mockWindows = [(310,box)]
        check(p.tryPerch(at:CGPoint(x:box.midX,y:box.maxY)), "controlled seat")
        tick(85)
        let r = p.panel.frame
        let head = CGPoint(x:r.minX+r.width*0.4,y:r.minY+r.height*0.68)
        for pt in [CGPoint(x:box.midX,y:box.maxY-12), CGPoint(x:box.midX,y:box.maxY+2),
                   CGPoint(x:r.minX+2,y:r.minY+2)] {
            check(p.updateHit(at:head), "head hit")
            requireTarget(head, p.panel)
            move(pt)
            check(p.panel.ignoresMouseEvents, "release immediately on movement")
            requireTarget(pt, host)
        }
    }
    p.hideHoverChrome()
    let title = CGPoint(x:box.midX,y:box.maxY-10)
    let start = PetRuntime.uptime()
    p.updateHoverChrome(cursor:title,now:start)
    p.updateHoverChrome(cursor:title,now:start+0.5)
    check(p.hoverPanel?.isVisible == false, "titlebar dwell does not summon toolbar")
    p.hideHoverChrome()
    let high = CGRect(x:area.maxX-700,y:area.maxY-300,width:700,height:300)
    mockWindows = [(311,high)]
    let edge = CGPoint(x:high.midX,y:high.maxY-4)
    p.move(to:display,fraction:0.5)
    check(p.tryPerch(at:edge,pointer:edge), "inset seat")
    tick(85)
    check(p.closePanel.isVisible && !Safety.titlebarStrip(high).intersects(p.closePanel.frame),
          "close control avoids the titlebar")
    mockWindows = [(311, high.offsetBy(dx:0,dy:-90))]
    check(p.trackSeat(now:PetRuntime.uptime()+1) && p.closePanel.frame.maxY == area.maxY-12,
          "control returns when the window moves away")
    print("PASS WindowServer targets between ticks at four sizes, inset titlebar clear")

    // Check actual AppKit button centers without pressing any system control.
    let titled = NSPanel(contentRect:box,styleMask:[.titled,.closable,.miniaturizable,.resizable,.nonactivatingPanel],
                         backing:.buffered,defer:false)
    titled.hidesOnDeactivate = false
    titled.level = .floating
    titled.alphaValue = 0.12
    titled.setFrame(box,display:true)
    titled.orderFrontRegardless()
    defer { titled.orderOut(nil) }
    p.move(to:display,fraction:0.5)
    let id = CGWindowID(titled.windowNumber)
    mockWindows = [(id,titled.frame)]
    check(p.tryPerch(at:CGPoint(x:box.minX+110,y:box.maxY)), "seat near window controls")
    tick(85)
    for kind in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton] {
        guard let button = titled.standardWindowButton(kind) else { fatalError("missing window button") }
        let frame = titled.convertToScreen(button.convert(button.bounds,to:nil))
        let pt = CGPoint(x:frame.midX,y:frame.midY)
        check(!p.updateHit(at:pt), "system control stays free")
        requireTarget(pt,titled)
    }
    mockCursor = CGPoint(x:box.minX+110,y:box.maxY-10)
    requireTarget(mockCursor,titled)
    PetRuntime.buttons = { 1 }
    let moved = box.offsetBy(dx:30,dy:25)
    titled.setFrame(moved,display:true)
    mockWindows = [(id,titled.frame)]
    check(p.trackSeat(now:PetRuntime.uptime()+1) && p.trackedWindow == moved, "follow dragged window")
    check(!p.updateHit(at:center(p.panel)) && p.panel.ignoresMouseEvents && p.held == nil, "no drag takeover")
    PetRuntime.buttons = { 0 }
    titled.orderOut(nil)
    print("PASS native close, minimize and zoom targets, controlled titlebar drag")

    // Only deliver local events after checking both the window and the underlying view.
    func exercise(_ point: CGPoint) {
        let local = host.convertPoint(fromScreen:point)
        func send(_ event:NSEvent) {
            check(target(point) == host.windowNumber, "overlay intercepted the next input")
            let view = host.contentView!.hitTest(local)
            check(view === counter, "underlying hit test")
            host.sendEvent(event)
        }
        func mouse(_ type: NSEvent.EventType, dx:CGFloat = 0) -> NSEvent {
            NSEvent.mouseEvent(with:type,location:CGPoint(x:local.x+dx,y:local.y),modifierFlags:[],
                timestamp:PetRuntime.uptime(),windowNumber:host.windowNumber,context:nil,
                eventNumber:1,clickCount:1,pressure:1)!
        }
        for _ in 0..<30 {
            send(mouse(.leftMouseDown))
            send(mouse(.leftMouseUp))
            send(mouse(.rightMouseDown))
            send(mouse(.rightMouseUp))
            send(mouse(.leftMouseDown))
            send(mouse(.leftMouseDragged,dx:10))
            send(mouse(.leftMouseUp,dx:10))
            for zoom in [false,true] {
                let wheel = CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:8,wheel2:0,wheel3:0)!
                // A synthetic wheel has no window. sendEvent reads its coordinates as local.
                wheel.location = CGPoint(x:local.x,y:NSScreen.screens[0].frame.maxY-local.y)
                if zoom { wheel.flags = .maskCommand }
                let event = NSEvent(cgEvent:wheel)!
                check(event.locationInWindow == local, "wheel uses the host's local coordinates")
                send(event)
            }
        }
    }
    p.move(to:display,fraction:0.5)
    p.requestWidth(144)
    mockWindows = [(310,box)]
    check(p.tryPerch(at:CGPoint(x:box.midX,y:box.maxY)), "seat for pass-through")
    mockCursor = .zero
    tick(85)
    let head = CGPoint(x:p.panel.frame.minX+p.panel.frame.width*0.4,y:p.panel.frame.minY+p.panel.frame.height*0.68)
    let corner = CGPoint(x:p.panel.frame.minX+2,y:p.panel.frame.minY+2)
    var now = PetRuntime.uptime()
    let bar = p.hoverPanel!, hint = p.hintPanel!
    for source in ["manual","timed","rule"] {
        mockCursor = head
        p.hideHoverChrome()
        p.syncMenu()
        now += 4
        p.updateHoverChrome(cursor:head, now:now)
        p.updateHoverChrome(cursor:head, now:now+0.4)
        // Keep this optional control over the counter instead of the desktop corner.
        p.closePanel.setFrameOrigin(CGPoint(x:box.midX+120,y:box.maxY))
        check(p.updateHit(at:head), "positive pet control")
        let closePoint = center(p.closePanel), barPoint = center(bar)
        requireTarget(head,p.panel)
        requireTarget(closePoint,p.closePanel)
        requireTarget(barPoint,bar)
        if source == "timed" {
            let away = CGPoint(x:area.minX,y:area.minY)
            p.updateHoverChrome(cursor:away,now:now+1)
            p.updateHoverChrome(cursor:away,now:now+2)
            check(bar.ignoresMouseEvents, "fading toolbar releases clicks")
        }
        switch source {
        case "manual": p.toggleLockClickThrough()
        case "timed": p.temporaryPass()
        default: p.applyForegroundRule(.quiet,name:"Test")
        }
        p.showHint("Test",glyph:.info,seconds:5)
        check(p.passThrough && hint.isVisible && hint.ignoresMouseEvents && !bar.isVisible &&
              !p.closePanel.isVisible && p.panel.ignoresMouseEvents, "pass withdraws controls")
        let before = counter.counts
        for pt in [head,corner,barPoint,center(hint),closePoint] {
            requireTarget(pt,host)
            exercise(pt)
        }
        check(counter.counts == before.map { $0+150 } && p.held == nil && !p.menuOpen &&
              !p.dragged && p.passThrough, "all five inputs reach the counter, got \(counter.counts)")
        print("PASS",source,"5 locations × 5 inputs × 30, no intercepted target")
        switch source {
        case "manual": p.toggleLockClickThrough()
        case "timed": p.endTemporaryPass()
        default: p.applyForegroundRule(.automatic,name:nil)
        }
    }
    p.hideHoverChrome()
    p.showCloseButton = false
    p.syncMenu()
    // Exercise AppKit's field editor without activating this accessory or typing in other apps.
    let editor = NSTextView(frame:CGRect(x:0,y:0,width:500,height:120))
    editor.isRichText = false
    counter.addSubview(editor)
    check(host.makeFirstResponder(editor), "local editor accepts focus")
    var expected = ""
    let windows: [NSWindow] = [p.panel,p.closePanel,bar,hint]
    func typeOne() {
        check(host.firstResponder === editor && windows.allSatisfy { !$0.isKeyWindow && !$0.canBecomeKey },
              "pet never takes the editor's focus")
        check(NSWorkspace.shared.frontmostApplication?.processIdentifier == front, "frontmost app remains unchanged")
        let ch = expected.count.isMultiple(of:2) ? "h" : "p"
        let key = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:PetRuntime.uptime(),
            windowNumber:host.windowNumber,context:nil,characters:ch,charactersIgnoringModifiers:ch,
            isARepeat:false,keyCode:ch == "h" ? 4 : 35)!
        host.sendEvent(key)
        expected += ch
        check(editor.string == expected, "editor input lost or duplicated")
    }
    mockCursor = .zero
    p.move(to:display,fraction:0.5)
    p.setMode(.free)
    check(p.planWalk(to:p.position.x+200,in:area,now:PetRuntime.uptime()), "walking near editor")
    for _ in 0..<30 { tick(2); typeOne() }
    check(p.state == .walk, "actual walk phase")
    p.move(to:display,fraction:0.5)
    p.setMode(.stay)
    p.activeReminder = LocalReminder(kind:.rest,fireAt:Date(timeIntervalSinceNow:-1))
    p.checkReminders(now:PetRuntime.uptime())
    check(p.activeReminder == nil && p.reminderInspectLine() != nil, "reminder delivered")
    for _ in 0..<30 { tick(); typeOne() }
    check(p.tryPerch(at:CGPoint(x:box.midX,y:box.maxY)), "seating near editor")
    for _ in 0..<30 { tick(3); typeOne() }
    check(p.state == .perched, "seated beside editor")
    for _ in 0..<15 {
        p.applyProtection(true,now:PetRuntime.uptime())
        typeOne()
        p.applyProtection(false,now:PetRuntime.uptime(),immediate:true)
        typeOne()
    }
    print("PASS editor receives",expected.count,"local keys during walk, reminder, seating and hide/reveal")

}
runDesktopChecks()
