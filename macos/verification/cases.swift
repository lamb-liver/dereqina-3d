p.setMode(.stay)
for w in PetSizes.presets {
    mockWindows=[]
    p.move(to:display,fraction:0.5)
    p.requestWidth(w)
    tick(8)
    let base=p.floorOrigin(in:area)
    let x=p.position.x
    check(p.widthPt==w,"size")
    releaseAt(300)
    check(p.state == .falling,"fall")
    tick(5)
    if w==144 { shot("falling") }
    tick(55)
    let error=abs(p.panel.frame.minY-base)
    check(p.state == .idle && error<=0.5 && abs(p.position.x-x)<0.5,"landing")
    if w==144 {shot("idle")}
    print(w,"pt after 60 ticks",p.state.rawValue,"floor error",error)
    let m=CGPoint(x:p.panel.frame.midX,y:p.panel.frame.midY)
    check(p.updateHit(at:m) && !p.panel.ignoresMouseEvents,"opaque")
    check(!p.updateHit(at:p.panel.frame.origin) && p.panel.ignoresMouseEvents,"corner")
    p.setMode(.quiet)
    check(menu("安靜陪伴") && !menu("滑鼠穿透中") && !menu("查看生效規則") && p.updateHit(at:m), "quiet permits clicks")
    p.setMode(.stay)
    let date=Date(timeIntervalSinceNow:600)
    p.startTemporaryPass(until:date)
    check(menu("恢復互動") && menu("滑鼠穿透中") && menu("計時穿透尚未結束") && !p.updateHit(at:m) && p.panel.ignoresMouseEvents,"temporary")
    p.expirePass(at:date.addingTimeInterval(-1))
    check(p.passThrough && prefs.object(forKey:"lockClickThrough")==nil,"duration and no permanent setting")
    p.applyForegroundRule(.quiet,name:"test")
    p.expirePass(at:date)
    check(p.temporaryUntil==nil && p.passThrough && !p.updateHit(at:m),"rule precedence")
    p.applyForegroundRule(.automatic,name:nil)
    check(p.updateHit(at:m),"return")
    p.temporaryPass();p.endTemporaryPass()
    check(!p.passThrough && p.updateHit(at:m),"manual return")
    let t=CACurrentMediaTime()
    func pat(_ a:[CGFloat],_ time:Double) -> Bool {
        var response=false
        for (i,f) in a.enumerated() {
            let q=CGPoint(x:p.panel.frame.minX+f*p.panel.frame.width,y:p.panel.frame.minY+0.88*p.panel.frame.height)
            if p.handleStroke(at:q,now:time+Double(i)*0.08) { response=true }
        }
        return response
    }
    let originalButtons = PetRuntime.buttons
    for mask in [1, 2] {
        PetRuntime.buttons = { mask }
        check(!pat([0.46,0.50,0.54,0.5,0.46],t-2) && p.state == .idle,
              "dragging outside the pet does not count as head strokes")
    }
    PetRuntime.buttons = originalButtons
    PetRuntime.systemReduceMotion = { true }
    check(p.reduceMotionEnabled && !pat([0.46,0.50,0.54,0.5,0.46],t-1), "system reduced motion suppresses stroke")
    PetRuntime.systemReduceMotion = { false }
    check(!p.reduceMotionEnabled && p.canPatHead() && p.view.prevImage == nil, "ready for normal head stroke")
    check(!pat([0.46,0.5,0.54],t),"one pass")
    check(pat([0.46,0.50,0.54,0.5,0.46],t+2), "recognize two-way head stroke")
    check(p.activeClipID=="look" && (p.view.emote == nil || p.view.emote?.text != "♥"),"stroke clip without heart")
    tick(12)
    if w==144 {shot("stroke")}
    p.doTuck(); p.triggerAction("look")
    check(p.queuedAction=="tuck" && menu("取消下一個動作") && menu("接著整理頭髮"),"pending")
    p.cancelQueuedAction()
    check(!menu("取消下一個動作") && p.activeClipID == "look", "cancel keeps current action")
    tick(144)
    check(p.state == .idle && p.view.emote==nil,"cancel")
    mockWindows=[(101,CGRect(x:area.midX-200,y:p.sitPoint.y+180,width:400,height:120))]
    releaseAt(300)
    check(p.state == .sitDown && p.seat != nil,"seat")
    check(!menu("晃晃腳"), "swing waits for seated pose")
    tick(85)
    check(p.state == .perched,"perched")
    let seatedMenu = p.contextMenu()
    let seatedActions = seatedMenu.items.first { $0.title == "起身後互動" }?.submenu
    check(seatedActions?.item(withTitle:"打招呼") != nil && seatedActions?.item(withTitle:"起身") == nil &&
          seatedActions?.item(withTitle:"晃晃腳") == nil, "no duplicated seated commands")
    if w==144 {shot("perched")}
    // The seated head occupies x=0.26...0.44 at this height. The standing
    // midline is transparent and must never respond to a stroke.
    let seatedY = p.panel.frame.minY + 0.68*p.panel.frame.height
    for (i,f) in [0.46,0.50,0.54,0.50,0.46].enumerated() {
        let q=CGPoint(x:p.panel.frame.minX+CGFloat(f)*p.panel.frame.width,y:seatedY)
        check(!p.handleStroke(at:q,now:t+6+Double(i)*0.08),"seated transparent area")
    }
    var seatedStroke=false
    for (i,f) in [0.31,0.35,0.39,0.35,0.31].enumerated() {
        let q=CGPoint(x:p.panel.frame.minX+CGFloat(f)*p.panel.frame.width,y:seatedY)
        if p.handleStroke(at:q,now:CACurrentMediaTime()+8+Double(i)*0.08) { seatedStroke=true }
    }
    check(seatedStroke && p.seat != nil && p.state == .perched,"seated stroke")
    p.doGreeting()
    check(p.state == .rising && p.activityName=="正在起身" && menu("取消下一個動作") && menu("起身後打招呼"),"rising")
    var sawDescent = false
    for _ in 0..<110 {
        tick()
        if p.inDescent && !sawDescent { sawDescent = menu("落地後打招呼") }
    }
    check(sawDescent, "pending after rise")
    check(p.activeClipID=="greeting" && abs(p.position.y-base)<0.01,"queued after landing")
    if w==144 {shot("wave")}
    tick(125)
    check(p.state == .idle,"finish")
    check(p.planWalk(to:x+180,in:area,now:CACurrentMediaTime()),"plan")
    p.setMode(.free)
    p.nextVisitAt = .infinity
    var drift:CGFloat=0
    for _ in 0..<280 { tick();drift=max(drift,abs(p.position.y-base));if p.state == .idle {break} }
    check(drift<0.01 && p.state == .idle && p.position.x>x+120,"walk")
    check(p.walkSpeed == 0 || p.state == .idle,"walk settled")
    p.setMode(.stay)
    print(w,"pt PASS hit, temporary pass, rule, stroke, queue, sill, rise, walk. walk Y drift",drift)
}
p.scheduleTickTimer()
func hz() -> Int {Int((1/p.timer!.timeInterval).rounded())}
tick(9)
check(hz()==15,"idle Hz")
mockCursor=CGPoint(x:p.panel.frame.midX,y:p.panel.frame.midY)
tick()
check(hz()==30,"near Hz")
mockCursor = CGPoint(x:-9000,y:-9000)
p.doGreeting()
tick(10)
check(hz()==15,"action Hz")
p.shielded=true
p.scheduleTickTimer()
check(p.timer==nil && !p.panel.isVisible && !p.closePanel.isVisible,"hidden")
print("PASS timers idle 15, nearby 30, gesture 15, hidden off. All panels offscreen.")
