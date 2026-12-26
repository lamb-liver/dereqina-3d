let targets=p.windowRects()
var found = 0
for screen in NSScreen.screens {
    let area=screen.visibleFrame
    for (_,box) in targets where area.contains(CGPoint(x:box.midX,y:box.maxY-6)) {
        p.move(to:screen,fraction:0.5)
        p.requestWidth(144)
        tick(6)
        // The top of an external canvas can be reserved for raised hands.
        // Keep the original built-in probe. All grips must pass actual hit testing.
        let f = p.panel.frame
        let heights: [CGFloat] = p.pack.externalGrab ? [0.88, 0.618, 0.5] : [0.88]
        let probes = heights.map { CGPoint(x: f.midX, y: f.minY + $0*f.height) }
        guard let h = probes.first(where: { p.acceptsPointer(at: $0) }) else {
            check(false, "no visible grab point")
            continue
        }
        if h != probes[0] { print("PASS skipped transparent grab point") }
        let goal=CGPoint(x:box.midX,y:box.maxY-4)
        if goal.y-h.y<30 {continue}
        func mouse(_ type:NSEvent.EventType,_ pt:CGPoint)->NSEvent {
            NSEvent.mouseEvent(with:type,location:p.panel.convertPoint(fromScreen:pt),modifierFlags:[],timestamp:CACurrentMediaTime(),windowNumber:p.panel.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        p.view.mouseDown(with:mouse(.leftMouseDown,h))
        p.view.mouseDragged(with:mouse(.leftMouseDragged,goal))
        let guide=p.view.sillGuide != nil
        p.view.mouseUp(with:mouse(.leftMouseUp,CGPoint(x:goal.x+5,y:goal.y)))
        tick(90)
        if p.state == .perched {
            check(guide && abs(p.sitPoint.y-min(area.maxY-p.panelSize.height*(1-CGFloat(p.pack.manifest.seatYFrac)),box.maxY))<=3,"anchor")
            print("PASS real",screen.localizedName,"headroom",Int(area.maxY-box.maxY),"inset",p.view.insideShelf,"state",p.state.rawValue)
            found+=1
        } else {print("SKIP unavailable or covered",Int(area.maxY-box.maxY))}
        check(!p.panel.isVisible && !p.closePanel.isVisible,"hidden")
    }
}
check(found>0,"no real window available")

// Use the connected displays and isolated sizes. No event leaves the test panels.
if NSScreen.screens.count >= 2 {
    let a = NSScreen.screens[0], b = NSScreen.screens[1]
    p.move(to:b, fraction:0.5)
    p.requestWidth(216)
    p.move(to:a, fraction:0.5)
    p.requestWidth(108)
    let origin = CGPoint(x:p.position.x+p.panelSize.width*0.5,y:p.position.y+p.panelSize.height*0.5)
    p.grab(origin)
    for _ in 0..<10 {
        for (screen, width) in [(b,216),(a,108)] {
            let aim = CGPoint(x:screen.visibleFrame.midX,y:screen.visibleFrame.midY)
            p.drag(aim)
            check(p.screen == screen && p.widthPt == width, "destination size on each screen crossing")
            check(abs(p.panel.frame.midX-aim.x) <= 1 && abs(p.panel.frame.midY-aim.y) <= 1, "stable center grip")
        }
    }
    p.move(to:a,fraction:0.5)
    print("PASS 10 display round trips, 108 and 216 pt, stable grip")
} else { print("SKIP display round trip requires two displays") }

// Exercise real WindowServer ordering with two short-lived, non-activating test panels.
// They never receive clicks or modify any of the user's windows.
func verifyControlledOcclusion() {
    p.move(to:display, fraction:0.5)
    p.requestWidth(144)
    let edge = CGPoint(x:area.midX.rounded(), y:area.midY.rounded())
    let base = panel(NSSize(width:520,height:220))
    let cover = panel(NSSize(width:240,height:180))
    defer { cover.orderOut(nil); base.orderOut(nil) }
    for window in [base,cover] {
        window.level = .normal
        window.ignoresMouseEvents = true
        window.alphaValue = 0.10
        window.hasShadow = false
    }
    base.setFrameOrigin(CGPoint(x:edge.x-260,y:edge.y-220))
    base.orderFrontRegardless()
    let target = CGWindowID(base.windowNumber)
    // WindowServer publishes order and bounds asynchronously. Compare with the
    // actual window list, which can omit a thin transparent border.
    @discardableResult
    func waitForFront(_ window: NSPanel) -> CGRect {
        let deadline = Date(timeIntervalSinceNow:1)
        repeat {
            if let (id, rect) = p.windowRects().first, id == CGWindowID(window.windowNumber),
               abs(rect.midX-window.frame.midX) <= 2, abs(rect.maxY-window.frame.maxY) <= 2 {
                return rect
            }
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.01))
        } while Date() < deadline
        fatalError("controlled window order did not settle")
    }
    waitForFront(base)
    check(p.sill(at:edge)?.id == target, "controlled edge available")
    cover.setFrameOrigin(CGPoint(x:edge.x+24,y:edge.y-90))
    cover.orderFrontRegardless()
    let overlap = waitForFront(cover)
    guard let clipped = p.sill(at:edge) else { fatalError("partial edge should remain usable") }
    check(clipped.id == target && clipped.line.maxX < overlap.minX, "guide stops before covering panel")
    cover.setFrameOrigin(CGPoint(x:edge.x-120,y:edge.y-90))
    waitForFront(cover)
    check(p.sill(at:edge) == nil && !p.tryPerch(at:edge, shown:clipped), "do not land through foreground window")
    cover.orderOut(nil)
    waitForFront(base)
    check(p.tryPerch(at:edge, expected:target), "uncovered edge usable again")
    tick(85)
    check(p.state == .perched, "settle before departure")
    p.doGreeting()
    tick(4)
    // Deliver events only to the test view while tracking a real WindowServer edge.
    let hit = CGPoint(x:p.panel.frame.width*0.4, y:p.panel.frame.height*0.67)
    func press(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with:type, location:hit, modifierFlags:[], timestamp:PetRuntime.uptime(),
                          windowNumber:p.panel.windowNumber, context:nil, eventNumber:1, clickCount:1, pressure:1)!
    }
    p.view.mouseDown(with:press(.leftMouseDown))
    check(p.held != nil && p.state == .rising, "press hits departing character")
    p.view.mouseUp(with:press(.leftMouseUp))
    check(p.held == nil && p.queuedAction == "greeting", "press preserves departure request")
    cover.orderFrontRegardless()
    waitForFront(cover)
    let time = PetRuntime.uptime()+1
    check(p.trackSeat(now:time) && p.invalidSeatSince != nil, "brief occlusion grace")
    check(!p.trackSeat(now:time+0.25) && p.seat == nil, "persistent occlusion releases seat")
    for _ in 0..<100 where p.inDescent { tick() }
    check(p.activeClipID == "greeting" && p.queuedAction == nil, "lost support delivers request after landing")
    check(!base.isKeyWindow && !cover.isKeyWindow, "test panels never claim keyboard focus")
    print("PASS simulated AppKit press during departure, real occlusion and queued greeting on landing")
    print("PASS controlled WindowServer edge, partial cover, stale preview, uncover and lost support")
}
verifyControlledOcclusion()

// Exercise fractional starting origins and off-center grabs across backing scales.
func verifyMixedScaleGrips() {
    guard NSScreen.screens.count >= 2 else { print("SKIP mixed grips need two screens"); return }
    let a = NSScreen.screens[0], b = NSScreen.screens[1]
    var worst: CGFloat = 0
    for width in PetSizes.presets {
        let other = 324 - width
        p.move(to:b, fraction:0.5)
        p.requestWidth(other)
        p.move(to:a, fraction:0.5)
        p.requestWidth(width)
        p.move(to:a, fraction:0.73)
        let x: CGFloat = 0.36, y: CGFloat = 0.62
        func anchor() -> CGPoint {
            let f = p.panel.frame
            return CGPoint(x:f.minX + f.width*x,y:f.minY + f.height*y)
        }
        p.grab(anchor())
        for _ in 0..<10 {
            for (screen, expected) in [(b,other),(a,width)] {
                let aim = CGPoint(x:screen.visibleFrame.midX,y:screen.visibleFrame.midY)
                p.drag(aim)
                check(p.screen == screen && p.widthPt == expected, "destination-specific width")
                worst = max(worst, abs(anchor().x-aim.x), abs(anchor().y-aim.y))
                check(worst <= 1, "off-center grab aligned to display pixel")
            }
        }
    }
    p.move(to:a, fraction:0.5)
    print("PASS 40 off-center round trips at",a.backingScaleFactor,b.backingScaleFactor,"max error per axis",worst)
}
verifyMixedScaleGrips()

// Feed actual WindowServer geometry through routing with a simulated foreground PID.
// The clear test panel never takes focus or receives clicks.
func verifyFullscreenBounds() {
    let screens = NSScreen.screens
    let displays = screens.map { CGRect(x:$0.frame.minX,y:screens[0].frame.maxY-$0.frame.maxY,
                                        width:$0.frame.width,height:$0.frame.height) }
    for (index, screen) in screens.enumerated() {
        let window = PetChromePanel(size: screen.frame.size)
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.level = .normal
        window.animationBehavior = .none
        window.setFrame(screen.frame,display:true)
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        let id = CGWindowID(window.windowNumber)
        let deadline = Date(timeIntervalSinceNow:1)
        var sample: ActivityWindow?
        repeat {
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.01))
            // During window ordering the server can briefly report a scaled frame.
            if let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow,id) as? [NSDictionary],
               let row = rows.first, let w = WindowScan.activity(row,excluding:-1), w.onScreen,
               w.id == id, w.bounds.size == screen.frame.size {
                sample = w
            }
        } while sample == nil && Date() < deadline
        guard let w = sample else { fatalError("missing fullscreen test window") }
        check(!window.isKeyWindow && w.bounds == displays[index], "WindowServer display transform")
        var session = PlaySession()
        let expected = screens.indices.first { $0 != index }.map(GameShield.Destination.rest) ?? .hidden
        for owner in [w.pid, pid_t(-1)] {
            let result = session.destination(front:owner, activeGame:false, windows:[w], displays:displays,
                fits:screens.map { _ in true },preferred:index,now:1)
            check(result == expected, "real fullscreen bounds remain protected across simulated focus change")
        }
    }
    print("PASS WindowServer fullscreen bounds on",screens.count,"screens, simulated focus change")
}
verifyFullscreenBounds()
