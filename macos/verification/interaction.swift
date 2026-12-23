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
