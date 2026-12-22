p.setMode(.stay)
p.timer?.invalidate()
var sim = CACurrentMediaTime()
PetRuntime.uptime = { sim }
func advance(_ step:Double) { sim += step; p.tick() }
for rate in [8,15,30] {
    resetPose()
    p.previousTime = sim
    p.enterState(.action,clip:"stretch",now:sim)
    for _ in 0..<rate*2 { advance(1.0/Double(rate)) }
    check((29...30).contains(p.frameIndex),"stretch phase at \(rate)")
    let last = p.frameIndex
    advance(0.75)
    check(p.frameIndex == last,"skip stalled time")
    for _ in 0..<rate*3 { advance(1.0/Double(rate)) }
    check(p.state == .idle,"stretch finishes at \(rate)")
    releaseAt(300)
    for _ in 0..<rate*5 { advance(1.0/Double(rate)) }
    check(p.state == .idle && abs(p.position.y-p.floorOrigin(in:area))<0.51,"landing at \(rate)")
}
PetRuntime.uptime = { CACurrentMediaTime() }
print("PASS 8/15/30 Hz, long stall, stretch completion and landing")
