// With ±2 ms scheduling jitter a 15 fps pose should span two 30 Hz ticks.
// Model absolute tick times, not a fixed per-tick error that would accumulate.
for id in ["start", "walk", "stop", "rightstart", "rightwalk", "rightstop", "idle", "sit", "perch", "swing", "greeting"] {
    let spec = p.pack.clip(id).spec
    func sample(_ time: Double, alignFrames: Bool = true) -> (Int, Bool) {
        CompanionSchedule.sample(spec, time: time, phase: 0, stretchLimit: nil, alignFrames: alignFrames)
    }
    let ticks = spec.frames * 2 * (spec.loop ? 20 : 1)
    for tick in 1..<ticks {
        let time = Double(tick) / 30 + (tick % 4 < 2 ? 0.002 : -0.002)
        check(sample(time) == ((tick / 2) % spec.frames, false), "even gait timing for \(id)")
    }
    check(sample(1/15.0 - 0.004).0 == 0, "do not round distant frames forward")
    check(sample(1/15.0 - 0.002, alignFrames: false).0 == 0, "ordinary sampling is unchanged")
    check(!sample(spec.duration - 0.002).1 && sample(spec.duration).1 == !spec.loop,
          "frame tolerance cannot finish a step early")
}
let framePeriod = 1.0 / 15
for offset in [-0.002, 0, 0.002, framePeriod / 2] {
    let time = 2 * framePeriod + offset
    let next = time + CompanionSchedule.firstRestDelay(time: time)
    check(abs(next - 3 * framePeriod) < 0.00001, "stay in phase after returning to 15 Hz")
}
print("PASS gait cadence, loop wrap, timer handoff and original deadlines")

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
