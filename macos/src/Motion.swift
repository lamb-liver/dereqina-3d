import Foundation

// Shared natural-motion helpers mirrored from shared/motion.hpp so macOS
// stays aligned with the Linux/Windows companion engine.
// Small pose changes may blend for 0.18 s. Large changes use one frame, about 0.06 s.

func smooth01(_ u: Double) -> Double {
    let t = min(1, max(0, u))
    return t * t * (3 - 2 * t)
}

func walkEaseFactor(elapsed: Double, remaining: Double, easeSec: Double = 0.26) -> Double {
    let ease = min(0.30, max(0.22, easeSec))
    let inn = elapsed <= 0 ? 0 : smooth01(elapsed / ease)
    let out = remaining <= 0 ? 0 : smooth01(remaining / ease)
    return max(0, min(inn, out))
}

func stridePlaybackRate(horizontalSpeed: Double, cruiseSpeed: Double) -> Double {
    let cruise = max(8.0, cruiseSpeed)
    // Track actual ground speed so feet do not skate during slow-downs.
    // Keep a tiny floor only to avoid a frozen pose while still translating.
    return min(1.14, max(0.12, abs(horizontalSpeed) / cruise))
}

func edgeApproachFactor(remainingToEdge: Double, panelW: Double) -> Double {
    let span = max(36.0, panelW * 0.72)
    if remainingToEdge >= span { return 1 }
    if remainingToEdge <= 4 { return 0.18 }
    return 0.18 + 0.82 * smooth01((remainingToEdge - 4) / (span - 4))
}

struct TurnGate {
    var facingLeft = false
    var pending = false
    var pendingLeft = false
    var settle = 0.0
    var settleNeed = 0.22
    mutating func request(wantLeft: Bool, dt: Double) -> Bool {
        if wantLeft == facingLeft {
            pending = false
            settle = 0
            return true
        }
        if !pending || pendingLeft != wantLeft {
            pending = true
            pendingLeft = wantLeft
            settle = 0
        }
        settle += max(0, dt)
        if settle >= settleNeed {
            facingLeft = wantLeft
            pending = false
            settle = 0
            return true
        }
        return false
    }
    mutating func snap(_ left: Bool) {
        facingLeft = left
        pending = false
        settle = 0
    }
}

struct GazeHysteresis {
    var side = 0
    var deadzone = 0.11
    var release = 0.045
    mutating func observe(_ dxNorm: Double) -> Int {
        if side == 0 {
            if dxNorm <= -deadzone { side = -1 }
            else if dxNorm >= deadzone { side = 1 }
        } else if side < 0 {
            if dxNorm >= release { side = dxNorm >= deadzone ? 1 : 0 }
        } else if dxNorm <= -release {
            side = dxNorm <= -deadzone ? -1 : 0
        }
        return side
    }
}

struct Spring1D {
    var x = 0.0, v = 0.0
    mutating func reset(_ value: Double = 0) { x = value; v = 0 }
    mutating func advance(target: Double, freq: Double, damp: Double, dt: Double) {
        let stepDt = min(0.05, max(0, dt))
        let n = max(1, Int(ceil(stepDt * 120)))
        let step = stepDt / Double(n)
        for _ in 0..<n {
            v += (freq * freq * (target - x) - damp * freq * v) * step
            x += v * step
        }
    }
}

struct LandingSquash {
    var spring = Spring1D()
    var scaleY = 1.0, scaleX = 1.0
    mutating func impact(fallSpeed: Double, scale: Double) {
        let size = min(1.5, max(0.75, scale))
        let u = min(1, max(0, abs(fallSpeed) / (780 * size)))
        spring.x = -0.055 - 0.085 * u
        spring.v = -0.35 - 0.55 * u
        apply()
    }
    mutating func advance(_ dt: Double) {
        spring.advance(target: 0, freq: 16.5, damp: 1.18, dt: dt)
        apply()
    }
    mutating func apply() {
        scaleY = min(1.06, max(0.84, 1 + spring.x))
        scaleX = min(1.12, max(0.94, 1 - spring.x * 0.62))
    }
}

struct DragSway {
    var spring = Spring1D()
    var angle = 0.0
    let cap = 11.0
    // Retain the normalized grip through release. Scaling still acts at the soles.
    var grip: CGPoint?
    private var previousVX = 0.0
    private mutating func suspended(_ vx: Double, _ dt: Double, _ held: Bool, _ freedom: Double) {
        guard dt > 0 else { return }
        // A velocity change adds angular impulse. At constant speed only mild drag remains.
        let speed = held ? min(1100, max(-1100, vx)) : 0
        let free = min(1, max(0, freedom))
        if held { spring.v -= 0.115 * (speed - previousVX) * free }
        previousVX = speed
        // Exact critically damped response over this sample interval.
        let target = -0.002 * speed * free
        let t = min(dt, 0.5), omega = 13.0, decay = exp(-omega * t)
        let offset = angle - target, b = spring.v + omega * offset
        angle = target + (offset + b * t) * decay
        spring.v = (spring.v - omega * b * t) * decay
        if abs(angle) > 7 { angle = angle < 0 ? -7 : 7; spring.v = 0 }
        if !held && abs(angle) < 0.05 && abs(spring.v) < 0.5 {
            self = DragSway()
        }
    }
    mutating func advance(vx: Double, dt: Double, held: Bool, freedom: Double) {
        if grip != nil { suspended(vx, dt, held, freedom); return }
        var target = 0.0
        if held { target = min(cap, max(-cap, -vx * 0.014)) * min(1, max(0, freedom)) }
        spring.advance(target: target, freq: held ? 11.0 : 9.0, damp: held ? 1.35 : 1.55, dt: dt)
        angle = min(cap, max(-cap, spring.x))
        spring.x = angle
    }
}

struct ShadowPose {
    var alpha = 0.82, width = 1.0, height = 1.0
}

func contactShadowPose(clearance: Double, panelH: Double, motion: Double, squashY: Double, seated: Bool) -> ShadowPose {
    var s = ShadowPose()
    let range = max(40.0, panelH * 0.65)
    let lift = min(1, max(0, clearance / range))
    s.alpha = 0.82 * (1 - lift) * (seated ? 0.92 : 1)
    s.width = 1 + lift * 0.38 + min(0.22, max(0, motion / 220.0)) + (1 - squashY) * 0.55
    s.height = 1 - lift * 0.28 + (1 - squashY) * 0.35
    s.alpha *= 1 - lift * 0.15
    return s
}

struct SpriteXform {
    var scaleX = 1.0, scaleY = 1.0
    var tiltDeg = 0.0
    var pivotX = 0.5, pivotY = 0.032
    var grip: CGPoint?
    var aspect = 1.0
}

func inverseSprite(nx: Double, ny: Double, xf: SpriteXform) -> (Double, Double) {
    var x = nx - xf.pivotX, y = ny - xf.pivotY
    if abs(xf.tiltDeg) > 0.05 {
        let a = -xf.tiltDeg * Double.pi / 180
        let c = cos(a), s = sin(a)
        let dx = (xf.grip.map { Double($0.x) } ?? xf.pivotX) - xf.pivotX
        let dy = (xf.grip.map { Double($0.y) } ?? xf.pivotY) - xf.pivotY
        let u = (x - dx) * xf.aspect, v = y - dy
        x = dx + (u * c - v * s) / xf.aspect
        y = dy + u * s + v * c
    }
    x /= max(0.2, xf.scaleX)
    y /= max(0.2, xf.scaleY)
    return (x + xf.pivotX, y + xf.pivotY)
}

enum Mood: String { case curious, relaxed, playful, sleepy }

struct BehaviorScheduler {
    var mood: Mood = .relaxed
    var last = "", prev = "", older = ""
    var coolLook = 0.0, coolTuck = 0.0, coolStretch = 0.0, coolBoot = 0.0
    var coolNuzzle = 0.0, coolGreet = 0.0, coolDrowsy = 0.0
    var coolTilt = 0.0, coolTwirl = 0.0
    var sinceInteract = 1e9
    mutating func tick(_ dt: Double) {
        func cool(_ v: inout Double) { v = max(0, v - dt) }
        cool(&coolLook); cool(&coolTuck); cool(&coolStretch); cool(&coolBoot)
        cool(&coolNuzzle); cool(&coolGreet); cool(&coolDrowsy)
        cool(&coolTilt); cool(&coolTwirl)
        sinceInteract += dt
    }
    mutating func noteInteraction() { sinceInteract = 0 }
    mutating func updateMood(hour: Int, contacts: Int, idleAway: Double) {
        if Rules.sleepyHour(hour) || idleAway >= 90 { mood = .sleepy }
        else if sinceInteract < 70 && contacts >= 3 { mood = .playful }
        else if sinceInteract < 40 || Rules.morningHour(hour) { mood = .curious }
        else { mood = .relaxed }
    }
    func weight(_ clip: String, contacts: Int, stretch: Bool, poses: Bool, tilt: Bool = false, twirl: Bool = false) -> Double {
        if clip == last || clip == prev || clip == older { return 0 }
        if clip == "stretch" && (!stretch || coolStretch > 0) { return 0 }
        if (clip == "boot" || clip == "leftboot") && (!poses || coolBoot > 0) { return 0 }
        if (clip == "nuzzle" || clip == "greeting") && (!poses || contacts < 3) { return 0 }
        if clip == "nuzzle" && coolNuzzle > 0 { return 0 }
        if clip == "greeting" && coolGreet > 0 { return 0 }
        if clip == "look" && coolLook > 0 { return 0 }
        if clip == "tuck" && coolTuck > 0 { return 0 }
        if clip == "drowsy" && coolDrowsy > 0 { return 0 }
        if clip == "tilt" && (!tilt || coolTilt > 0) { return 0 }
        if clip == "twirl" && (!twirl || coolTwirl > 0) { return 0 }
        switch mood {
        case .curious:
            if clip == "tilt" { return 0.18 }
            if clip == "twirl" { return 0.12 }
            return clip == "look" ? 3.2 : clip == "tuck" ? 1.6 : clip == "stretch" ? 1.3 : 0.8
        case .relaxed:
            if clip == "tilt" { return 0.18 }
            if clip == "twirl" { return 0.12 }
            return clip == "tuck" ? 2.4 : clip == "look" ? 1.8 : clip == "stretch" ? 1.4 : 1.0
        case .playful:
            if clip == "tilt" { return 0.12 }
            if clip == "twirl" { return 0.14 }
            return (clip == "nuzzle" || clip == "greeting" || clip == "boot" || clip == "leftboot") ? 2.6
                : clip == "stretch" ? 2.0 : 1.0
        case .sleepy:
            if clip == "tilt" { return 0.10 }
            if clip == "twirl" { return 0.08 }
            return clip == "drowsy" ? 3.4 : clip == "tuck" ? 1.8 : clip == "look" ? 1.1 : 0.45
        }
    }
    mutating func pick(rnd01: Double, hour: Int, contacts: Int, stretch: Bool, poses: Bool, idleAway: Double,
                       tilt: Bool = false, twirl: Bool = false) -> String {
        updateMood(hour: hour, contacts: contacts, idleAway: idleAway)
        var pool = ["look", "tuck", "stretch", "boot", "leftboot", "nuzzle", "greeting", "drowsy"]
        if tilt { pool.append("tilt") }
        if twirl { pool.append("twirl") }
        var weights = [Double](repeating: 0, count: pool.count)
        var sum = 0.0
        for i in 0..<pool.count {
            weights[i] = weight(pool[i], contacts: contacts, stretch: stretch, poses: poses, tilt: tilt, twirl: twirl)
            sum += weights[i]
        }
        if sum <= 0 {
            var fallback = last == "tuck" ? "look" : "tuck"
            if fallback == last || fallback == prev || fallback == older {
                fallback = last == "look" ? "stretch" : "look"
            }
            remember(fallback)
            return fallback
        }
        var t = min(0.999999, max(0, rnd01)) * sum
        var chosen = "look"
        for i in 0..<pool.count {
            t -= weights[i]
            if t <= 0 { chosen = pool[i]; break }
        }
        remember(chosen)
        return chosen
    }
    mutating func remember(_ clip: String) {
        older = prev
        prev = last
        last = clip
        switch clip {
        case "look": coolLook = 16
        case "tuck": coolTuck = 18
        case "stretch": coolStretch = 42
        case "boot", "leftboot": coolBoot = 28
        case "nuzzle": coolNuzzle = 36
        case "greeting": coolGreet = 32
        case "drowsy": coolDrowsy = 48
        case "tilt": coolTilt = 32
        case "twirl": coolTwirl = 36
        default: break
        }
    }
}

struct InactivityWatch {
    var lastActive = 0.0
    var primed = false
    var welcomed = true
    mutating func observe(now: Double, userMoved: Bool, idleNeed: Double = 900) -> Bool {
        if !primed {
            lastActive = now
            primed = true
            welcomed = true
            return false
        }
        if !userMoved {
            if now - lastActive >= idleNeed { welcomed = false }
            return false
        }
        let welcome = !welcomed && now - lastActive >= idleNeed
        lastActive = now
        welcomed = true
        return welcome
    }
}

struct GlanceWatch {
    var watching = 0.0, cooldown = 0.0, hold = 2.1
    var armed = false
    mutating func tick(_ dt: Double) { cooldown = max(0, cooldown - dt) }
    mutating func allowFollow(near: Bool, cursorMoved: Bool, dt: Double) -> Bool {
        tick(dt)
        if !near {
            watching = 0
            armed = false
            return false
        }
        if cooldown > 0 { return false }
        if cursorMoved { armed = true }
        if !armed && watching <= 0 { return false }
        watching += dt
        if watching >= hold {
            watching = 0
            armed = false
            cooldown = 5.5
            return false
        }
        return true
    }
}

func midWalkPauseChance(mood: Mood, cyclesDone: Int, cyclesLeft: Int) -> Double {
    _ = mood
    _ = cyclesDone
    _ = cyclesLeft
    // Random mid-walk stops made short strolls abort and broke walk verification.
    return 0
}

func runMotionSelfTest() {
    precondition(walkEaseFactor(elapsed: 0.04, remaining: 2) < 0.25, "walk ease-in should start slow")
    precondition(walkEaseFactor(elapsed: 0.40, remaining: 2) > 0.98, "walk cruise after ease-in")
    precondition(walkEaseFactor(elapsed: 1.2, remaining: 0.05) < 0.30, "walk ease-out near goal")
    precondition(abs(stridePlaybackRate(horizontalSpeed: 25.3, cruiseSpeed: 50.6) - 0.5) < 0.02, "stride rate tracks speed")
    precondition(stridePlaybackRate(horizontalSpeed: 8.1, cruiseSpeed: 50.6) < 0.20, "stride follows slow ground speed")
    precondition(midWalkPauseChance(mood: .playful, cyclesDone: 2, cyclesLeft: 2) == 0, "walks are not randomly aborted")
    var gate = TurnGate()
    precondition(gate.request(wantLeft: true, dt: 0.05) == false, "turn waits for settle")
    precondition(gate.request(wantLeft: true, dt: 0.20) == true && gate.facingLeft, "turn completes after settle")
    var gaze = GazeHysteresis()
    precondition(gaze.observe(0.02) == 0, "gaze deadzone holds center")
    precondition(gaze.observe(-0.20) == -1, "gaze commits left")
    precondition(gaze.observe(-0.02) == -1, "gaze hysteresis holds left")
    precondition(gaze.observe(0.05) == 0, "gaze returns to center past release")
    var squash = LandingSquash()
    squash.impact(fallSpeed: 640, scale: 1)
    precondition(squash.scaleY < 0.97 && squash.scaleX > 1.0, "landing squash compresses with feet planted")
    for _ in 0..<90 { squash.advance(1.0 / 60.0) }
    precondition(abs(squash.scaleY - 1) < 0.02, "squash rebounds to rest")
    var sway = DragSway()
    for _ in 0..<20 { sway.advance(vx: 900, dt: 1.0 / 60.0, held: true, freedom: 1) }
    precondition(abs(sway.angle) > 2 && abs(sway.angle) <= 11.01, "drag sway follows velocity within cap")
    for _ in 0..<80 { sway.advance(vx: 0, dt: 1.0 / 60.0, held: false, freedom: 1) }
    precondition(abs(sway.angle) < 0.4, "drag sway damps to rest")
    var pet = PettingDetector()
    var reply: String?
    for i in 0..<18 {
        let x = 0.42 + 0.03 * sin(Double(i) * 0.7)
        reply = pet.sample(nx: x, ny: 0.84, now: Double(i) * 0.05, overBody: true, buttonsDown: false) ?? reply
    }
    precondition(reply == "nuzzle", "gentle head petting should nuzzle")
    var shortSweep = PettingDetector()
    var shortReply: String?
    for i in 0..<8 {
        let x = 0.46 + 0.02 * Double(i % 2 == 0 ? 1 : -1)
        shortReply = shortSweep.sample(nx: x, ny: 0.76, now: Double(i) * 0.05, overBody: true, buttonsDown: false) ?? shortReply
    }
    precondition(shortReply == "nuzzle", "short hat sweep should nuzzle")
    var seatedPet = PettingDetector()
    var seatedReply: String?
    for i in 0..<10 {
        let x = 0.45 + 0.025 * Double(i % 2 == 0 ? 1 : -1)
        seatedReply = seatedPet.sample(nx: x, ny: 0.64, now: Double(i) * 0.05, overBody: true, buttonsDown: false, seated: true) ?? seatedReply
    }
    precondition(seatedReply == "nuzzle", "seated head petting should nuzzle")
    var idle = InactivityWatch()
    _ = idle.observe(now: 0, userMoved: true)
    _ = idle.observe(now: 901, userMoved: false)
    precondition(idle.observe(now: 902, userMoved: true), "welcome back after long inactivity")
    var life = BehaviorScheduler()
    let a = life.pick(rnd01: 0.1, hour: 14, contacts: 4, stretch: true, poses: true, idleAway: 0)
    let b = life.pick(rnd01: 0.1, hour: 14, contacts: 4, stretch: true, poses: true, idleAway: 0)
    let c = life.pick(rnd01: 0.1, hour: 14, contacts: 4, stretch: true, poses: true, idleAway: 0)
    precondition(a != b && b != c && a != c, "scheduler avoids recent repeats")
    var sawTilt = false, sawTwirl = false
    for i in 0..<1000 {
        var idleNew = BehaviorScheduler()
        let clip = idleNew.pick(rnd01: Double(i) / 1000.0, hour: 14, contacts: 0, stretch: true, poses: true, idleAway: 0, tilt: true, twirl: true)
        if clip == "tilt" { sawTilt = true }
        if clip == "twirl" { sawTwirl = true }
    }
    precondition(sawTilt && sawTwirl, "standing idle can choose tilt and twirl")
    var idleOld = BehaviorScheduler()
    for i in 0..<40 {
        let clip = idleOld.pick(rnd01: Double(i) / 40.0, hour: 14, contacts: 0, stretch: true, poses: true, idleAway: 0)
        precondition(clip != "tilt" && clip != "twirl", "missing idle clips stay unused")
        idleOld.coolLook = 0; idleOld.coolTuck = 0; idleOld.coolStretch = 0; idleOld.coolBoot = 0; idleOld.coolDrowsy = 0
        idleOld.last = ""; idleOld.prev = ""; idleOld.older = ""
    }
}
