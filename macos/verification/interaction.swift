// Exercise actual controller transitions with isolated preferences and a simulated ledge.
func checkSeatedTransitions() {
    check(CompanionTransitions.perchPhase(completedPat:true,builtIn:false,frames:75) == 0, "external perch")
    check(CompanionTransitions.perchPhase(completedPat:true,builtIn:true,frames:24) == 0, "short perch")
    resetPose()
    let ledge = CGRect(x:area.midX-200,y:area.midY-160,width:400,height:160)
    mockWindows = [(1001,ledge)]
    check(p.tryPerch(at:CGPoint(x:ledge.midX,y:ledge.maxY)), "sit for pat")
    let now = PetRuntime.uptime()
    p.enterState(.perched,clip:"seatpat",now:now)
    p.clipTime = 23.7 / 15
    tick()
    check(p.activeClipID == "perch" && p.frameIndex == 24 && p.view.prevImage == nil, "no duplicate frame or blend")
    tick(2)
    check(p.frameIndex == 25, "continue perch phase")
    let before = p.social.contacts
    for i in 0..<23 {
        p.enterState(.perched,clip:"seatpat",now:now)
        p.clipTime = Double(i)/15
        tick()
        let swing = p.perch.nextSwing
        p.kickFeet()
        tick(3)
        check(p.activeClipID == "swing" && p.view.prevImage == nil && p.perch.nextSwing == swing &&
              p.social.contacts == before, "interrupted pat cannot complete")
    }
    resetPose()
    print("PASS seated pat alignment, interruptions and external pack fallback")
}
checkSeatedTransitions()

func checkPointerDwell() {
    var dwell = PointerDwell()
    for i in 0...12 {
        let t = Double(i)/120
        dwell.sample(at:t, inside:true)
        if i % 4 == 0 { dwell.sample(at:t, inside:true) }
    }
    check(abs(dwell.duration - 0.1) < 1e-8, "120 Hz drag and simultaneous timer")
    dwell.sample(at:1, inside:false)
    dwell.sample(at:2, inside:true)
    dwell.sample(at:300, inside:true)
    check(dwell.duration == 0.1, "wake cannot fill dwell")
}
checkPointerDwell()

func checkClickWindow() {
    let interval = NSEvent.doubleClickInterval
    let click = ClickCandidate(zone:.coat, pressed:1, matchingSecond:false)
    check(click.count(reported:0,released:1.01,interval:interval) == nil, "zero count")
    check(click.count(reported:1,released:1.01+interval,interval:interval) == nil, "long press")
    func settle() { RunLoop.main.run(until:Date(timeIntervalSinceNow:interval + 0.04)) }
    resetPose()
    let body = point(0.5,0.55)
    let head = point(0.5,0.87)
    p.grab(body,clicks:1)
    p.release(clicks:0,at:body)
    settle()
    check(p.state == .idle, "zero count cannot start action")
    p.grab(body,clicks:1)
    p.release(clicks:1,at:body)
    mockCursor = body
    var longest = 0, run = 0, last = -1
    for _ in 0..<Int(interval * 30) {
        tick()
        let shown = p.view.sample!
        check(shown.clip.spec.id == "idle" && p.view.prevImage == nil, "pending idle fast path")
        run = shown.index == last ? run+1 : 1
        last = shown.index
        longest = max(longest,run)
    }
    check(longest <= 6, "no frozen anticipation")
    p.grab(head,clicks:2)
    check(p.activeClipID == "greeting", "cross-zone first single on second down")
    p.release(clicks:2,at:head)
    settle()
    check(p.queuedAction == "nuzzle", "cross-zone second single")
    resetPose()
    p.grab(head,clicks:1)
    p.release(clicks:1,at:head)
    p.grab(head,clicks:2)
    settle()
    check(p.state == .idle, "second press cancels single immediately")
    p.release(clicks:0,at:head)
    settle()
    check(p.state == .idle, "invalid second release cannot trigger stretch")
    print("PASS click boundaries, cross-zone singles, longest unchanged ticks at 30 Hz", longest)
}
checkClickWindow()

func checkAutonomousInterrupts() {
    resetPose()
    let original = PetRuntime.uptime
    var clock = original()
    PetRuntime.uptime = { clock }
    defer { PetRuntime.uptime = original }
    for id in ["nuzzle", "tuck", "greeting", "look", "stretch", "drowsy"] {
        let spec = p.pack.clip(id).spec
        var worst = 0.0
        for i in 0..<spec.frames {
            p.enterState(.action,clip:id,now:clock,firstFrame:i,autonomous:true)
            p.view.endBlend()
            p.triggerAction(id)
            check(p.frameIndex == i && p.queuedAction == nil, "same action never rewinds")
            let start = clock
            p.previousTime = clock
            p.triggerAction("boot")
            while p.activeClipID != "boot" && clock-start < 1 {
                clock += 0.125
                p.tick()
            }
            check(p.activeClipID == "boot" && p.queuedAction == nil, "player takes priority")
            worst = max(worst,clock-start)
        }
        check(worst <= 0.5, "reserve half a second for click confirmation")
        print("PASS interruption",id,spec.frames,"frames, max post-confirmation simulated seconds at 8 Hz",worst)
    }
    resetPose()
}
checkAutonomousInterrupts()
