p.shielded=false
p.resetBond()
check(p.pack.hasPoses,"extras")
func resetPose(_ width:Int=144) {
    p.move(to:display,fraction:0.5)
    p.requestWidth(width)
    p.nextLifeAt = .infinity; p.nextVisitAt = .infinity
    mockCursor=CGPoint(x:-9000,y:-9000)
    mockWindows=[]
    p.social.rest()
    tick(9)
}
func point(_ x:Double,_ y:Double)->CGPoint {
    let r=p.panel.frame
    return CGPoint(x:r.minX+r.width*x,y:r.minY+r.height*y)
}
func verifySillChanges(_ width: Int) {
    resetPose(width)
    p.setMode(.free)
    let box = CGRect(x: area.midX-210, y: area.midY-260, width: 420, height: 260)
    let anchor = CGPoint(x: box.minX+116, y: box.maxY)
    mockWindows = [(140, box)]
    check(p.tryPerch(at: anchor), "initial wide seat")
    tick(85)
    // A press can arrive between the previous opaque hit and the next display tick.
    let head = point(0.4,0.68)
    let edge = CGPoint(x:p.sitPoint.x, y:box.maxY+2)
    let title = CGPoint(x:p.sitPoint.x, y:box.maxY-4)
    func press(_ at: CGPoint) {
        let event = NSEvent.mouseEvent(with:.leftMouseDown, location:p.panel.convertPoint(fromScreen:at),
            modifierFlags:[], timestamp:PetRuntime.uptime(), windowNumber:p.panel.windowNumber,
            context:nil, eventNumber:1, clickCount:1, pressure:1)!
        p.view.mouseDown(with:event)
    }
    check(p.updateHit(at:head), "opaque head is interactive")
    let edgeHit = p.updateHit(at:edge)
    let originalButtons = PetRuntime.buttons
    PetRuntime.buttons = { 1 }
    check(!p.updateHit(at:head) && p.panel.ignoresMouseEvents, "external drag passes through")
    PetRuntime.buttons = originalButtons
    _ = p.updateHit(at:head)
    press(title)
    check(p.held == nil && !edgeHit, "titlebar and top resize edge must pass through")
    for _ in 0..<30 {
        _ = p.updateHit(at:head)
        press(p.panel.frame.origin)
        check(p.held == nil, "transparent corner never grabs after a stale hit")
        _ = p.updateHit(at:head)
        press(title)
        check(p.held == nil && !p.updateHit(at:edge) && p.panel.ignoresMouseEvents, "titlebar and edge stay clear")
    }
    press(head)
    check(p.held != nil, "valid grab starts")
    PetRuntime.buttons = { 1 }
    _ = p.updateHit(at:title)
    check(!p.panel.ignoresMouseEvents, "an existing pet drag retains capture")
    PetRuntime.buttons = originalButtons
    p.held = nil
    p.toggleStayOnSill()
    check(p.stayOnSill && p.mode == .free && CompanionMode.load(prefs) == .free, "window lock preserves free mode")
    let statusMenu = NSMenu()
    p.populate(statusMenu, context: false)
    let commands = statusMenu.item(withTitle: "互動")?.submenu
    check(commands?.item(withTitle: "取消留在這個窗沿") != nil && menu("取消留在這個窗沿"), "same lock controls in both menus")
    p.standAt = 0
    tick()
    check(p.state == .perched, "lock prevents automatic departure")
    p.toggleStayOnSill()
    tick()
    check(!p.stayOnSill && p.state == .perched && p.standAt > PetRuntime.uptime(), "release does not immediately interrupt sitting")
    p.toggleStayOnSill()
    let start = CACurrentMediaTime()+2
    let narrow = CGRect(x: box.minX+70, y: box.minY+12, width: 210, height: box.height)
    mockWindows = [(140, narrow)]
    _ = p.trackSeat(now: start)
    check(abs(p.sitPoint.x-(narrow.minX+100)) < 0.01 && abs(p.sitPoint.y-narrow.maxY) < 0.01,
          "resize respects titlebar controls")
    let tiny = CGRect(x: narrow.minX, y: narrow.minY, width: 130, height: narrow.height)
    mockWindows = [(140, tiny)]
    _ = p.trackSeat(now: start+1)
    check(p.invalidSeatSince != nil && p.state == .perched, "too narrow begins grace period")
    mockWindows = [(140, box)]
    _ = p.trackSeat(now: start+1.1)
    check(p.invalidSeatSince == nil && abs(p.sitPoint.x-anchor.x) < 0.01, "recover original fraction after resize")
    // A strip too small to accept a new seat cannot support an existing one.
    let cover = CGRect(x:anchor.x+6, y:box.minY+40, width:200, height:box.height)
    mockWindows = [(141,cover),(140,box)]
    _ = p.trackSeat(now: start+2)
    _ = p.trackSeat(now: start+2.25)
    check(p.state == .falling && !p.stayOnSill && p.mode == .free, "covered ledge releases lock")
    p.setMode(.stay)
    tick(100)
    check(p.state == .idle && p.seat == nil, "lost support finishes landing")
    mockWindows = [(140,box)]
    check(p.tryPerch(at: anchor), "re-seat after losing support")
    tick(85)
    p.setMode(.quiet)
    p.toggleStayOnSill()
    check(p.mode == .quiet && CompanionMode.load(prefs) == .quiet, "lock leaves quiet mode intact")
    p.doGreeting()
    check(p.state == .rising && !p.stayOnSill, "queued gesture releases window lock")
    p.setMode(.stay)
    tick(175)
}
for width in PetSizes.presets { verifySillChanges(width) }
print("PASS window-specific lock, safe resize, transient recovery, partial occlusion and landing at four sizes")
print("PASS 30 stale titlebar and transparent presses at each size, protected resize edge and drag capture")

for width in PetSizes.presets {
    for kind in ["hat","sole","shift","last","tiled","flush","moved","covered","replaced","closed","miss"] {
        resetPose(width)
        let edge=kind=="flush" ? area.maxY : area.midY
        let box=CGRect(x:area.midX-200,y:edge-320,width:400,height:320)
        mockWindows=[(73,box)]
        if kind=="tiled" {mockWindows.insert((81,box.offsetBy(dx:0,dy:318)),at:0)}
        if kind=="covered" {mockWindows.insert((82,box.offsetBy(dx:0,dy:180)),at:0)}
        let h=point(0.5,0.88)
        var dest=CGPoint(x:h.x,y:edge-(kind=="flush" ? 6 : 0))
        if kind=="sole" { dest.y += (0.88-CGFloat(p.pack.manifest.footYFrac))*p.panelSize.height }
        if kind=="miss" {dest.y-=68}
        p.grab(h)
        p.drag(kind=="last" ? CGPoint(x:h.x,y:edge-56) : dest)
        if kind=="shift" {dest.x+=8}
        if kind=="closed" {mockWindows=[]}
        if kind=="moved" {mockWindows=[(73,box.offsetBy(dx:0,dy:16))]}
        if kind=="replaced" {mockWindows=[(74,box)]}
        p.release(clicks:1,at:dest)
        let good=["hat","sole","shift","last","tiled","flush"].contains(kind)
        check((p.seat != nil)==good,"release \(kind) \(width)")
        tick(87)
        if good {
            check(p.state == .perched && p.seat?.id==73,"stable \(kind) \(width)")
            check(p.view.insideShelf==(kind=="flush"),"shelf")
            check(p.panel.frame.maxY<=area.maxY+0.5,"headroom")
            if width==144 && kind=="flush" {shot("shelf")}
            if kind=="hat" {
                mockWindows=[]
                let now=CACurrentMediaTime()+1
                _=p.trackSeat(now:now)
                _=p.trackSeat(now:now+0.16)
                check(p.state == .falling,"lost ledge")
            }
        } else {check(p.state == .idle,"fall \(kind)")}
    }
    print("PASS",width,"hat, sole, shift +8, last point, overlap 2, flush, moved 16, covered, replaced, closed, miss, lost support")
}
resetPose()
let eye=point(0.5,0.87)
for (name,dx,dy,expected) in [("left",-165.0,0.0,18),("right",165,0,26),("up",0,150,40)] {
    mockCursor=CGPoint(x:eye.x+dx,y:eye.y+dy)
    tick(14)
    check(["gaze","breath"].contains(p.view.sample?.clip.spec.id ?? "") && (p.view.sample!.index%45)==expected,name)
    shot(name)
}
p.temporaryPass();tick(2)
check(p.view.sample?.clip.spec.id=="idle","no gaze during pass")
p.endTemporaryPass()
resetPose()
p.grab(point(0.5,0.8))
let q=CGPoint(x:eye.x,y:area.midY)
p.drag(q)
Thread.sleep(forTimeInterval:0.295)
tick()
let f=p.view.sample!.index
check(p.view.sample!.clip.spec.id=="wriggle","held")
shot("hold")
Thread.sleep(forTimeInterval:0.22)
tick()
check(p.view.sample!.index != f,"moving")
p.release(clicks:1,at:q)
tick(75)
check(p.state == .idle,"release")
func stroke(_ time:Double) {
    for (i,x) in [0.46,0.50,0.54,0.5,0.46].enumerated(){
        _=p.handleStroke(at:point(x,0.88),now:time+Double(i)*0.08)
    }
}
p.resetBond()
let t=CACurrentMediaTime()+20
for i in 0..<8 {
    stroke(t+Double(i)*16)
    tick(17)
    check(p.social.contacts==i+1,"count \(i) got \(p.social.contacts)")
    check(p.activeClipID==(i<2 ? "look":"nuzzle"),"bond reply")
    if i==2 {shot("smile")}
    tick(130)
}
check(SocialState(defaults: prefs).contacts==8,"stored")
p.resetBond()
check(SocialState(defaults: prefs).contacts==0,"reset")
p.social.contact(t+160);p.social.contact(t+161)
check(p.social.contacts==1,"rate limit")
p.resetBond()
for value in [0,3,8] {
    resetPose()
    p.social.contacts=value
    p.social.away=44.91
    tick(5)
    check(p.activeClipID=="look" && p.social.stage==1,"wait")
    tick(140)
    p.social.away=119.91
    tick(5)
    check(p.activeClipID=="drowsy" && p.social.stage==2,"doze")
    tick(22)
    if value==0 {shot("sleep")}
    mockCursor=point(0.5,0.55)
    tick(1)
    check(p.activeClipID==(value==0 ? "look":value==3 ? "greeting":"nuzzle"),"welcome")
}
print("PASS gaze L/R/up, pass-through, animated grip, stroke level 3/8, cooldown, reset, wait 45/120, welcome x3")

resetPose()
p.social.stage=2
p.social.away=149.98
tick(4)
check(p.social.stage==0 && p.social.away<1,"wake by herself")
p.setMode(.quiet)
mockCursor=point(0.5,0.8)
tick(10)
check(p.view.sample?.clip.spec.id=="idle" && p.social.away==0,"quiet")
p.setMode(.stay)
p.toggleResponses()
tick(10)
check(p.view.sample?.clip.spec.id=="idle","responses off")
p.toggleResponses()
print("PASS automatic wake, quiet, disabled")
// Exercise both feet and both directions; capture the real NSView playback.
for w in PetSizes.presets {
 for sign:CGFloat in [-1,1] {
    resetPose(w)
    p.setMode(.free)
    p.nextVisitAt = .infinity; p.nextLifeAt = .infinity
    let initial=p.position, distance=CGFloat(w)*1.27
    check(p.planWalk(to:initial.x+distance*sign,in:area,now:CACurrentMediaTime()),"walk plan")
    // The optional 220 ms turn begins in idle. Do not count that as arrival.
    for _ in 0..<10 where p.state == .idle { tick() }
    check(p.state == .startWalk, "turn starts walk")
    var blends=0,oldX=initial.x
    var turns=Set<Int>()
    for _ in 0..<300 {
        tick()
        let id=p.view.sample!.clip.spec.id
        if p.state == .startWalk || p.state == .walk || p.state == .stopWalk {
            check(id.hasPrefix("right") == (sign>0) && !p.view.flipX,"own side")
            if p.state != .startWalk, let prev = p.view.previousSample, p.view.prevImage != nil {
                check(prev.clip.spec.id.hasPrefix("right") == (sign>0),"never blend opposing feet")
                blends+=1
            }
            if w==144 && sign<0 {
                if p.state == .startWalk && p.frameIndex<=7 && turns.insert(p.frameIndex).inserted {shot("turn\(p.frameIndex)")}
                if p.state == .stopWalk && turns.insert(100+p.frameIndex).inserted {shot("stop\(p.frameIndex)")}
            }
        }
        check((p.position.x-oldX)*sign>=(-0.001) && abs(p.position.y-initial.y)<0.01,"walk direction")
        oldX=p.position.x
        if p.state == .idle {break}
    }
    check(p.state == .idle && blends<=8 && (p.position.x-initial.x)*sign > CGFloat(w),"end stride")
    print("PASS",w,sign<0 ? "left":"right","travel",abs(p.position.x-initial.x),"blend ticks",blends)
    p.setMode(.stay)
 }
}
resetPose()
p.setMode(.free)
let beforeTurn = p.position.x
check(p.planWalk(to:beforeTurn-200,in:area,now:CACurrentMediaTime()),"pending turn")
p.doGreeting()
tick(12)
check(p.activeClipID=="greeting" && p.position.x==beforeTurn,"manual input cancels pending turn")
p.setMode(.stay)
for i in [1,6,12,20,35,54,66,76,85] {
    resetPose()
    p.setMode(.free)
    p.nextLifeAt = .infinity; p.nextVisitAt = .infinity
    check(p.planWalk(to:p.position.x+280,in:area,now:CACurrentMediaTime()),"plan interrupt")
    tick(i)
    p.doGreeting()
    check(p.state == .stopWalk && p.view.sample?.clip.spec.id == "rightstop","stop on request")
    check(menu("收步後打招呼"), "pending while stopping")
    check(p.view.sample?.index == p.frameIndex, "visible stop pose matches playback at interruption \(i)")
    tick(4)
    let elapsedStop = p.clipTime
    p.beginStopWalk(now: CACurrentMediaTime())
    check(p.clipTime == elapsedStop, "repeated stop does not rewind the gesture")
    tick(41)
    check(p.activeClipID=="greeting","manual transition")
    p.setMode(.stay)
}
for sit in [false,true] {
    resetPose()
    let hand=point(0.5,0.45)
    let dest=CGPoint(x:hand.x,y:hand.y+375)
    if sit {mockWindows=[(80,CGRect(x:p.sitPoint.x-220,y:p.sitPoint.y+175,width:440,height:200))]}
    p.grab(hand);p.drag(dest)
    Thread.sleep(forTimeInterval:0.32);tick()
    p.release(clicks:1,at:dest)
    let expected=sit ? "settle":"flight"
    check(p.view.sample!.clip.spec.id==expected && p.view.prevImage==nil,"bridge start")
    tick(6)
    check(p.view.sample!.clip.spec.id==expected,"bridge middle")
    tick(95)
    check(sit ? p.state == .perched : p.state == .idle,"bridge end")
    if sit {
        check(p.updateHit(at:point(0.4,0.68)),"seated head")
        check(!p.updateHit(at:point(0.8,0.65)),"empty space")
    }
}
print("PASS nine interrupted walks, grip to seat, grip to flight and seated hit mask")
// Seated reactions must not break support or rewind on repeated clicks.
func clickPet(_ x:Double,_ y:Double, times:Int=1) {
    let hand=point(x,y)
    p.grab(hand); p.release(clicks:times,at:hand)
}
clickPet(0.40,0.67)
check(p.activeClipID=="perch","seated tap waits for double-click")
RunLoop.main.run(until:Date(timeIntervalSinceNow:NSEvent.doubleClickInterval+0.04))
tick(13)
check(p.activeClipID=="seatpat" && p.seat != nil,"perched response")
tick(10)
clickPet(0.4,0.66)
RunLoop.main.run(until:Date(timeIntervalSinceNow:NSEvent.doubleClickInterval+0.04))
check(p.frameIndex>0,"do not rewind")
clickPet(0.51,0.14)
RunLoop.main.run(until:Date(timeIntervalSinceNow:NSEvent.doubleClickInterval+0.04))
check(p.activeClipID=="swing" && p.state == .perched,"swing")
tick(157)
check(p.activeClipID=="perch","rest between swings")
mockWindows=[]
Thread.sleep(forTimeInterval:0.28)
tick(1)
Thread.sleep(forTimeInterval:0.35)
tick(84)
print("PASS seat pat, repeated tap, swing, pause")
for (x,y,id) in [(0.50,0.87,"nuzzle"),(0.45,0.12,"boot"),(0.55,0.12,"leftboot"),(0.62,0.58,"tuck"),(0.50,0.55,"greeting")] {
    resetPose()
    clickPet(x,y)
    tick()
    if id=="tuck" || id=="greeting" {
        check(p.state == .idle && p.view.sample!.clip.spec.id=="idle" && p.view.emote == nil,"neutral anticipation stays text-ready "+id)
    }
    RunLoop.main.run(until:Date(timeIntervalSinceNow:NSEvent.doubleClickInterval+0.05))
    check(p.activeClipID==id,"touch "+id)
    if id=="tuck" || id=="greeting" {tick(); check(p.frameIndex < 7,"play full gesture after neutral glance")}
}
resetPose()
clickPet(0.5,0.55);tick(1);clickPet(0.5,0.55,times:2)
RunLoop.main.run(until:Date(timeIntervalSinceNow:NSEvent.doubleClickInterval+0.04))
check(p.activeClipID=="stretch","double-click cancels wave")
print("PASS five zones, anticipatory motion, double-click")
for sign:Double in [-1,1] {
    var physics=FollowThrough()
    var seen=Set<Int>()
    for t in 0...180 {
        let vx=(t<5 || t>65) ? 0:sign*950
        let vy=(t>95 && t<114) ? 1100.0:0.0
        if let pose=physics.sample(.init(dx:vx,dy:vy),time:Double(t)/120,scale:1) {
            check((0...9).contains(pose) && t<179,"settle")
            seen.insert(pose)
        }
    }
    check(seen.count>=3 && (seen.contains(8) || seen.contains(9)),"independent springs")
}
print("PASS lateral inertia, heave, return to neutral")
resetPose()
p.setMode(.free)
p.nextLifeAt = .infinity; p.nextVisitAt = .infinity
p.stateTimeLeft=60
p.curiosity=Curiosity()
mockCursor=point(2.65,0.55)
tick(32)
check(p.state == .idle,"stationary at launch")
mockCursor.x+=14
tick(12)
check(p.state == .idle,"no immediate pursuit")
tick(20)
if p.state != .startWalk {print("approach diagnostic",p.state,p.curiosity,p.panel.frame,area,mockCursor,PetRuntime.cursor(),p.social,p.mode,p.exploreEnabled,p.effectiveLowPower)}
check(p.state == .startWalk,"approach")
tick(150)
check(p.state == .idle && mockCursor.x-p.panel.frame.midX>0.78*p.panel.frame.width && p.stateTimeLeft>0,"arrival gap and attention")
mockCursor.x+=190; tick(28)
check(p.state == .idle,"cooldown")
resetPose()
p.curiosity=Curiosity()
p.stateTimeLeft=60
p.nextLifeAt = .infinity; p.nextVisitAt = .infinity
tick(2)
mockCursor=point(2.65,0.55);tick(30)
check(p.state == .idle,"fast pointer jump is not an invitation")
mockCursor.x+=10; tick(30)
check(p.state == .startWalk,"approach to interrupt")
mockCursor=point(-2,0.55);tick()
check(p.state == .stopWalk,"withdraw pointer")
print("PASS intentional approach, pause, cooldown, abandon")

resetPose()
p.setMode(.free)
p.nextLifeAt = .infinity
p.nextVisitAt = .infinity
check(p.planWalk(to:p.position.x+280,in:area,now:CACurrentMediaTime()), "start walk before reduced motion")
tick(25)
p.toggleReduceMotion()
check(p.reduceMotionEnabled && p.state == .stopWalk, "reduced motion stops roaming")
tick(60)
check(p.state == .idle, "stop settles without another walk")
let reducedGrab = point(0.5,0.5)
let reducedDrop = CGPoint(x:reducedGrab.x+80,y:reducedGrab.y+180)
p.grab(reducedGrab)
p.drag(reducedDrop)
Thread.sleep(forTimeInterval:0.15)
tick()
check(p.dragged && p.view.dragTiltDeg == 0 && p.view.sample?.clip.spec.id != "wind" &&
      p.view.sample?.clip.spec.id != "wriggle", "drag works without swing")
p.release(clicks:1,at:reducedDrop)
tick(100)
p.doGreeting()
p.doTuck()
p.toggleReduceMotion()
check(p.queuedAction == "tuck", "changing motion preference preserves requested action")
tick(230)
p.setMode(.stay)
print("PASS reduced motion, drag, stop and explicit queue")

// Simulate input thresholds without changing system mouse settings.
for distance in [0.0, 2.0, 3.0, 4.0] {
    resetPose()
    let press = point(0.5,0.5)
    let end = CGPoint(x:press.x+distance, y:press.y)
    p.grab(press)
    p.drag(end)
    check(p.dragged == (distance > 3), "3 pt drag threshold")
    p.release(clicks:1, at:end)
    if distance <= 3 { p.grab(press); p.release(clicks:2, at:press) }
    RunLoop.main.run(until:Date(timeIntervalSinceNow:NSEvent.doubleClickInterval + 0.04))
    check(distance > 3 ? p.activeClipID != "greeting" : p.activeClipID == "stretch", "no single tap after double click or drag")
}
resetPose()
p.doGreeting()
p.doTuck()
p.doStretch()
check(p.queuedAction == "stretch", "latest request wins")
let hand = point(0.5,0.55)
p.grab(hand)
p.drag(CGPoint(x:hand.x,y:hand.y+70))
check(p.queuedAction == nil, "direct drag cancels queued gesture")
p.release(clicks:1, at:CGPoint(x:hand.x,y:hand.y+70))
tick(100)
check(p.state == .idle && p.queuedAction == nil, "no stale request after landing")
for width in PetSizes.presets {
    for height in [2.0, 4.0, 109.0, 110.0, 111.0, 300.0] {
        for velocity in [-300.0, 0.0, 450.0] {
            let path = DropPlan(cause:.release,height:height,scale:Double(width)/144,downward:velocity,
                                start:20,x:50,horizontal:800,bounds:0...100)
            var last = height
            for n in 0...120 {
                let time = path.duration * Double(n)/120
                let y = path.remaining(at:time)
                check(y >= 0 && y <= last+1e-6 && path.pose(at:time).isFinite, "monotone drop")
                check((0...100).contains(path.horizontal(at:time)), "throw stays within display")
                last = y
            }
            check(last == 0 && path.remaining(at:path.contactTime) == 0, "stays grounded")
        }
    }
}
print("PASS click, drag and queue priority, 72 drop paths at four sizes")

// Preserve the latest request through departure and landing until a drag is confirmed.
func verifyCommandInterruptions() {
    let changes = NotificationCenter()
    p.observeMotionChanges(in: changes)
    func setSystemMotion(_ reduced: Bool) {
        PetRuntime.systemReduceMotion = { reduced }
        changes.post(name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object:nil)
    }
    p.setMode(.stay)
    for width in PetSizes.presets {
        resetPose(width)
        let box = CGRect(x:area.midX-220, y:area.midY-220, width:440, height:220)
        mockWindows = [(301,box)]
        check(p.tryPerch(at:CGPoint(x:box.midX, y:box.maxY)), "seat before queued command")
        tick(85)
        p.doGreeting()
        check(p.state == .rising && p.queuedAction == "greeting", "rise before greeting")
        clickPet(0.4,0.67)
        check(p.queuedAction == "greeting", "rising click")
        p.doTuck()
        for _ in 0..<90 { if p.state == .falling { break }; tick() }
        check(p.state == .falling && p.queuedAction == "tuck", "latest request during rise")
        clickPet(0.5,0.55)
        check(p.queuedAction == "tuck", "falling click")
        p.doGreeting()
        for _ in 0..<60 { if p.state == .landing { break }; tick() }
        check(p.state == .landing && p.queuedAction == "greeting", "contact before pending greeting")
        clickPet(0.5,0.55)
        check(p.queuedAction == "greeting", "landing click")
        var played = [String]()
        for _ in 0..<180 {
            let previous = p.state
            tick()
            if p.state == .action && previous != .action { played.append(p.activeClipID) }
        }
        check(played == ["greeting"] && p.state == .idle && p.queuedAction == nil, "play once")
    }
    print("PASS rising, falling and landing clicks, latest command once at four sizes")

    resetPose()
    releaseAt(260)
    p.doTuck()
    let hand = point(0.5,0.55)
    let moved = CGPoint(x:hand.x+4,y:hand.y)
    p.grab(hand)
    p.drag(CGPoint(x:hand.x+3,y:hand.y))
    check(!p.dragged && p.queuedAction == "tuck", "within threshold preserves the landing request")
    p.drag(moved)
    check(p.dragged && p.queuedAction == nil, "actual drag cancels landing request")
    p.release(clicks:1,at:moved)
    tick(90)
    check(p.state == .idle, "no replay after second drag")
    p.doGreeting()
    p.doTuck()
    p.applyProtection(true, now:PetRuntime.uptime())
    check(p.queuedAction == nil, "hide cancels the queue")
    p.shielded = false
    resetPose()
    p.setMode(.free)
    p.facingLeft = false
    check(p.planWalk(to:p.position.x-200,in:area,now:PetRuntime.uptime()),"turn before hide")
    p.applyProtection(true, now:PetRuntime.uptime())
    p.shielded = false // resume offscreen
    tick(12)
    check(p.state == .idle, "turn after hide")
    resetPose()
    p.facingLeft = false
    check(p.planWalk(to:p.position.x+260,in:area,now:PetRuntime.uptime()),"walk before system change")
    for _ in 0..<100 where p.state == .startWalk { tick() }
    check(p.state == .walk, "cruising")
    setSystemMotion(true)
    tick()
    check(p.state == .stopWalk, "system motion switch")
    p.doTuck()
    tick(45)
    check(p.activeClipID == "tuck", "explicit request survives reduced motion stop")
    setSystemMotion(false)

    resetPose()
    let target = CGPoint(x:p.sitPoint.x, y:p.sitPoint.y+160)
    mockWindows = [(302,CGRect(x:target.x-220,y:target.y-160,width:440,height:160))]
    p.startVisit((302,target), in:area, now:PetRuntime.uptime())
    tick(12)
    check(p.state == .hopping && p.position.y > p.floorOrigin(in:area)+10, "hop in progress")
    setSystemMotion(true)
    check(p.inDescent && p.visit == nil && p.hop == nil, "system preference interrupts hop safely")
    tick(90)
    check(p.state == .idle && abs(p.position.y-p.floorOrigin(in:area)) < 0.1, "settled after interrupted hop")
    check(p.tryPerch(at:target), "manual seating under reduced motion")
    tick(85)
    p.standAt = 0
    tick(2)
    check(p.state == .perched, "no automatic departure under reduced motion")
    p.nextLifeAt = 0
    p.nextVisitAt = 0
    setSystemMotion(false)
    tick()
    check(p.state == .perched && p.standAt > PetRuntime.uptime() &&
          p.nextVisitAt > PetRuntime.uptime() && p.nextLifeAt > PetRuntime.uptime(), "no overdue activity on restore")
    p.standUp()
    check(p.state == .rising, "explicit departure still works")
    p.setMode(.stay)
    resetPose()
    print("PASS drag threshold, hide, interrupted turn, live motion changes during walk, hop and perch")
}
verifyCommandInterruptions()

func verifyPackQueueReset() throws {
    let original = p.pack!
    let loaded = try PetPack(rootURL:original.rootURL)
    p.doGreeting()
    p.doTuck()
    check(p.queuedAction == "tuck", "pending before pack reload")
    p.installPack(loaded,persist:false)
    check(p.activeClipID == "idle" && p.queuedAction == nil && !menu("取消下一個動作"), "pack clears queue and menu")
    clickPet(0.5,0.55)
    tick()
    check(p.view.sample?.clip.spec.id == "idle" && p.view.emote == nil, "pending tap before restoring pack")
    p.installPack(original,persist:false)
    RunLoop.main.run(until:Date(timeIntervalSinceNow:NSEvent.doubleClickInterval+0.05))
    tick(12)
    check(p.state == .idle && p.queuedAction == nil && p.view.sample?.clip.spec.id == "idle", "no tap replay after restore")
    print("PASS pack reload clears queued gesture, menu and pending single-click timer")
}
try verifyPackQueueReset()

func verifyModeBoundaries() {
    p.setMode(.stay)
    resetPose()
    p.facingLeft = false
    let origin = p.position
    p.curiosity = Curiosity()
    mockCursor = point(2.65,0.55)
    tick(32)
    mockCursor.x += 14
    tick(40)
    check(p.state == .idle && p.position == origin, "stay mode never approaches the cursor")
    p.nextLifeAt = 0
    mockCursor = CGPoint(x:-9000,y:-9000)
    tick(2)
    check(p.state == .action && p.position == origin, "stay still allows in-place gestures")
    resetPose()
    p.setMode(.free)
    p.facingLeft = false
    check(p.planWalk(to:p.position.x+260,in:area,now:PetRuntime.uptime()), "walk before power change")
    for _ in 0..<100 where p.state == .startWalk { tick() }
    check(p.state == .walk, "walking before power change")
    p.lowPowerMode = true
    tick()
    check(p.state == .stopWalk, "low power stops automatic walk")
    p.doGreeting()
    p.doTuck()
    tick(50)
    check(p.activeClipID == "tuck" && p.queuedAction == nil, "power pause preserves latest explicit request")
    p.lowPowerMode = false

    resetPose()
    let box = CGRect(x:area.midX-220,y:area.midY-220,width:440,height:220)
    mockWindows = [(510,box)]
    check(p.tryPerch(at:CGPoint(x:box.midX,y:box.maxY)), "seat before pass")
    tick(85)
    p.temporaryPass()
    p.standAt = 0
    tick(3)
    check(p.state == .perched, "pass prevents automatic departure")
    p.standUp()
    check(p.state == .rising, "manual stand still works during pass")
    p.endTemporaryPass()
    p.setMode(.stay)
    resetPose()
    p.doGreeting()
    p.doTuck()
    p.temporaryPass()
    func menuBar() -> NSMenu {
        let m = NSMenu()
        p.populate(m,context:false)
        return m
    }
    func timedPassEnabled(_ m:NSMenu) -> Bool? {
        m.item(withTitle:"計時選項")?.submenu?.item(withTitle:"滑鼠穿透 10 分鐘")?.isEnabled
    }
    let bar = menuBar()
    for m in [bar,p.contextMenu()] {
        check(m.items.first?.title.contains("滑鼠穿透中") == true &&
              m.items.first?.title.contains("接著整理頭髮") == false &&
              m.item(withTitle:"恢復互動") != nil && m.item(withTitle:"取消下一個動作") == nil,
              "pass cancels queued gesture and retains recovery")
    }
    check(timedPassEnabled(bar) == false, "no duplicate timer")
    let restore = bar.item(withTitle:"恢復互動")!
    check(NSApp.sendAction(restore.action!,to:restore.target,from:restore), "recover through menu")
    check(!p.passThrough && p.queuedAction == nil && timedPassEnabled(menuBar()) == true,
          "recover without replaying cancelled action")
    p.temporaryPass()
    p.doTuck()
    check(p.queuedAction == "tuck", "explicit request during pass")
    p.cancelQueuedAction()
    check(p.passThrough && p.queuedAction == nil && menu("恢復互動"), "cancel without ending timed pass")
    p.endTemporaryPass()
    print("PASS stay mode, low-power stop, seated pass and independent recovery with queued action")
    resetPose()
}
verifyModeBoundaries()
check(p.pack.hasClip("tilt") && p.pack.hasClip("seattilt") && p.pack.hasClip("twirl"), "new idle clips load")
check(p.pack.clip("tilt").images.count == 36 && p.pack.clip("seattilt").images.count == 36 &&
      p.pack.clip("twirl").images.count == 48, "new idle clip frames")
check(p.pack.clip("tilt").opaque(frame: 0, normX: 0.5, normYFromBottom: 0.5, flippedX: false,
                                threshold: p.pack.manifest.alphaThreshold), "tilt mask hits the body")
check(p.pack.clip("seattilt").spec.seated && p.pack.clip("seattilt").spec.angle == 35, "seattilt stays seated")
resetPose()
p.setMode(.stay)
p.nextLifeAt = .infinity
p.enterState(.action, clip: "tilt", now: PetRuntime.uptime(), autonomous: true)
check(p.activeClipID == "tilt" && p.view.sample?.clip.spec.id == "tilt", "tilt plays from its own frames")
tick(90)
check(p.state == .idle && p.activeClipID == "idle" && p.view.sample?.clip.spec.id == "idle", "tilt returns to idle")
p.enterState(.action, clip: "twirl", now: PetRuntime.uptime(), autonomous: true)
check(p.activeClipID == "twirl", "twirl plays from its own frames")
tick(110)
check(p.state == .idle && p.activeClipID == "idle", "twirl returns to idle")
resetPose()
p.setMode(.stay)
let tiltSill = CGRect(x: area.midX-210, y: area.midY-260, width: 420, height: 260)
mockWindows = [(7, tiltSill)]
check(p.tryPerch(at: CGPoint(x: tiltSill.midX, y: tiltSill.maxY)), "sit for seattilt")
tick(90)
check(p.state == .perched && p.activeClipID == "perch", "perch before seattilt")
p.perch.nextSwing = 99
p.perch.nextSeattilt = PetRuntime.uptime() - 0.1
tick(2)
check(p.activeClipID == "seattilt" && p.state == .perched, "seated idle can choose seattilt")
tick(90)
check(p.activeClipID == "perch" && p.state == .perched && p.seat != nil, "seattilt returns to perch")
mockWindows = []
let extrasRoot = FileManager.default.temporaryDirectory.appendingPathComponent("dereqina-old-extras-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: extrasRoot, withIntermediateDirectories: true)
try! FileManager.default.createSymbolicLink(at: extrasRoot.appendingPathComponent("pack"),
                                            withDestinationURL: URL(fileURLWithPath: CommandLine.arguments[1]))
let extrasCopy = extrasRoot.appendingPathComponent("Extras")
try! FileManager.default.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent("Extras"),
                                  to: extrasCopy)
var extrasMeta = try! JSONSerialization.jsonObject(with: Data(contentsOf: extrasCopy.appendingPathComponent("manifest.json"))) as! [String: Any]
var extrasClips = extrasMeta["clips"] as! [[String: Any]]
extrasClips.removeAll { ["tilt", "seattilt", "twirl"].contains($0["id"] as? String ?? "") }
extrasMeta["clips"] = extrasClips
try! JSONSerialization.data(withJSONObject: extrasMeta).write(to: extrasCopy.appendingPathComponent("manifest.json"))
let previousResources = PetRuntime.resources
PetRuntime.resources = extrasRoot
let oldPack = try! PetPack(rootURL: URL(fileURLWithPath: CommandLine.arguments[1]))
check(oldPack.hasPoses && oldPack.specCount == 26 && !oldPack.hasClip("tilt") && !oldPack.hasClip("twirl") &&
      !oldPack.hasClip("seattilt"), "old Extras without new clips still loads")
check(oldPack.clip("tilt").spec.id == "idle", "missing tilt does not substitute another clip")
PetRuntime.resources = previousResources
try? FileManager.default.removeItem(at: extrasRoot)
print("PASS tilt, twirl, seattilt load, playback, return and old Extras fallback")
