import Foundation
import CoreGraphics

// Measure travel in panel coordinates. Small movements accumulate until
// there is one clear pass and a return over the opaque hat or hair.
struct HeadStroke {
    private var start: CGFloat?
    private var extreme: CGFloat = 0
    private var last: CGFloat = 0
    private var sign: CGFloat = 0
    private var began = 0.0
    private var lastMotion = 0.0
    private var lastReaction = -Double.infinity
    private var stage = 0

    mutating func interrupt() {
        start = nil
        sign = 0
    }

    func awaitingReturn(at now:Double) -> Bool {
        sign != 0 && now-lastMotion <= 0.48 && now-began <= 1.35
    }

    mutating func sample(x:CGFloat, at now:Double) -> String? {
        let distance: CGFloat = 0.028
        guard now-lastReaction >= 1.2 else { interrupt(); return nil }
        guard let origin=start, now-lastMotion <= 0.48, now-began <= 1.35 else {
            start=x; last=x; extreme=x; sign=0
            began=now; lastMotion=now
            return nil
        }
        if abs(x-last) < 0.003 { return nil }
        last=x; lastMotion=now
        if sign == 0 {
            guard abs(x-origin) >= distance else { return nil }
            sign=x > origin ? 1 : -1
            extreme=x
            return nil
        }
        if (x-extreme)*sign > 0 { extreme=x; return nil }
        guard (extreme-x)*sign >= distance else { return nil }
        interrupt()
        guard now-began >= 0.10 else { return nil }
        if now-lastReaction > 14 { stage=0 }
        let sequence = ["look","tuck","drowsy"]
        let reaction=sequence[stage]
        stage=(stage+1)%sequence.count
        lastReaction=now
        return reaction
    }
}

// The panel travels to a fixed floor. Knee compression uses the pack's own
// poses with the soles planted, so neither the panel nor its mask is scaled.
// Velocity is measured in screen points per second, independent of the
// number of mouse events. Ignore subpixel jitter and expire old throws.
struct DragMotion {
    private var point = CGPoint.zero
    private var stamp: Double = 0
    private var speed = CGVector.zero

    mutating func begin(_ p: CGPoint, at now: Double) {
        point = p
        stamp = now
        speed = .zero
    }

    mutating func sample(_ p: CGPoint, at now: Double) {
        let dt = now-stamp
        guard dt >= 0.004 else { return }
        defer { point = p; stamp = now }
        guard dt <= 0.12 else { speed = .zero; return }
        let weight = 1 - exp(-dt/0.035)
        func axis(_ d: CGFloat, old: CGFloat) -> CGFloat {
            let value = min(1100,max(-1100,d/dt))
            return old + (value-old)*weight
        }
        speed.dx = axis(p.x-point.x,old:speed.dx)
        speed.dy = axis(p.y-point.y,old:speed.dy)
    }

    func velocity(at now:Double) -> CGVector {
        let u = min(1,max(0,(now-stamp-0.025)/0.095))
        let remaining = 1-u*u*(3-2*u)
        return CGVector(dx:speed.dx*remaining,dy:speed.dy*remaining)
    }

    func release(at now:Double) -> CGVector {
        let v = velocity(at:now)
        let sideways = max(0,abs(v.dx)-55)*0.32
        return CGVector(dx:v.dx<0 ? -sideways : sideways,dy:max(0,-v.dy-25))
    }
}

enum DropCause: String { case release, departure, lostSupport, interrupted }

struct DropPlan {
    let cause: DropCause
    let height, initialSpeed, topSpeed, gravity, accelerationTime, cruiseTime, brakeTime: Double
    let startPose, airPose, contactPose, deepestPose, compression, recovery: Double
    private var flightTime: Double { accelerationTime + cruiseTime + brakeTime }
    // A seated character needs time to unfold even if the sill is low.
    var contactTime: Double { max(flightTime, startPose < 12 ? 0.39 : 0) }
    let startX, drift: CGFloat
    func horizontal(at t: Double) -> CGFloat {
        let u = max(0, min(1, t / max(0.001, min(contactTime, 0.42))))
        return startX + drift * (1 - pow(1-u, 3))
    }
    var duration: Double { contactTime + compression + recovery }

    init(cause: DropCause, height h: Double, scale: Double, downward: Double, start: Double, x: CGFloat = 0, horizontal: CGFloat = 0,
         bounds: ClosedRange<CGFloat> = 0...0) {
        self.cause = cause
        height = max(0,h)
        let size = max(0.75,min(1.5,scale))
        let strength = min(1,sqrt(height/(420 * size)))
        let factor = sqrt(size)
        // Impart only recent downward momentum. Upward throws do not
        // launch a borderless window off the top of a display.
        let entry: Double
        switch cause {
        case .release:
            gravity = 1710 * factor
            entry = max(0,min(260 * factor,downward * 0.40))
        case .departure:
            gravity = 1550 * factor
            entry = 22 * factor
        case .lostSupport:
            gravity = 1850 * factor
            entry = 65 * factor
        case .interrupted:
            gravity = 1680 * factor
            entry = 36 * factor
        }
        let brake = 9800.0 * factor
        initialSpeed = min(entry,sqrt(2 * gravity * height) * 0.55)
        let cap = min(910,(650 + 215 * min(1,height/(800 * size))) * factor)
        let peak = sqrt((2 * height + initialSpeed * initialSpeed/gravity) / (1/gravity + 1/brake))
        topSpeed = min(cap,peak)
        accelerationTime = (topSpeed - initialSpeed)/gravity
        brakeTime = topSpeed/brake
        let ramp = (initialSpeed + topSpeed) * accelerationTime/2 + topSpeed * brakeTime/2
        cruiseTime = max(0,height - ramp)/max(1,topSpeed)

        // Coordinates on the 36-frame reference rise. Keep the soles at
        // the same height throughout contact (reference frames 19...31).
        startX = x
        let impulse = min(1, height/(160*size)) * min(0.42,accelerationTime+cruiseTime+brakeTime)
        let travel = max(-36*size, min(36*size, horizontal * impulse / 3))
        drift = cause == .release ? min(bounds.upperBound,max(bounds.lowerBound,x+travel))-x : 0
        startPose = min(35,max(0,start))
        // Ease into a crouch only as the release clears the floor. A
        // 4 pt adjustment should not have the same landing as a full jump.
        let u = min(1,max(0,(height/size - 4)/48))
        let impact = u*u*(3-2*u)
        let reach = min(1,height/(130*size))
        let tuck:Double = cause == .lostSupport ? 11 : (cause == .departure ? 8 : 9)
        airPose = 31 - (1 + tuck * reach)*impact
        contactPose = 31 - (2 + 3 * reach)*impact
        let bend = (1 + (cause == .departure ? 4 : 5) * strength)*impact
        deepestPose = max(19,contactPose - bend)
        compression = 0.035 + 0.032*impact + 0.046*strength
        recovery = 0.055 + 0.080*impact + 0.125*strength
    }

    func remaining(at t:Double) -> Double {
        if t <= 0 { return height }
        if t >= contactTime { return 0 }
        let t = t * flightTime / contactTime
        if t < accelerationTime {
            return max(0,height - initialSpeed*t - gravity*t*t/2)
        }
        let left = flightTime-t
        if left > brakeTime { return topSpeed*(left-brakeTime/2) }
        return topSpeed * left * left / (2 * max(0.00001,brakeTime))
    }

    func pose(at t:Double) -> Double {
        func ease(_ value:Double) -> Double {
            let u = max(0,min(1,value))
            return u*u*(3-2*u)
        }
        func mix(_ a:Double,_ b:Double,_ u:Double) -> Double { a+(b-a)*ease(u) }
        if t < contactTime {
            if contactPose > 29 && startPose >= 12 {
                return mix(startPose,contactPose,t/max(0.001,contactTime))
            }
            let seated = startPose < 12
            let tuckTime = min(contactTime * (seated ? 0.80 : 0.52),seated ? 0.40 : 0.24)
            let reachTime = min(contactTime * (seated ? 0.19 : 0.32),0.19)
            let extend = contactTime - reachTime
            // Relax the knees progressively instead of holding the same pose
            // for most of a long fall. Keep very short drops close to standing.
            let depth = min(1,max(0,(extend-tuckTime)/0.56))
            let gathered = max(18,airPose-2*depth)
            let ready = mix(airPose,25,depth)
            if t < tuckTime {
                let u = t/max(0.001,tuckTime)
                return seated ? startPose + (gathered-startPose)*u : mix(startPose,gathered,u)
            }
            if t < extend { return mix(gathered,ready,(t-tuckTime)/max(0.001,extend-tuckTime)) }
            return mix(ready,contactPose,(t-extend)/max(0.001,reachTime))
        }
        let since = t-contactTime
        if since < compression { return mix(contactPose,deepestPose,since/compression) }
        return mix(deepestPose,31,(since-compression)/recovery)
    }

    func index(at t:Double, frames:Int) -> Int {
        let last = max(0,frames-1)
        return max(0,min(last,Int((pose(at:t)*Double(last)/35).rounded())))
    }
}


// Both directions share the pack's planted-foot segment of rise.
struct SillHop {
    let from, to: CGPoint
    let prepare, flight, arc: Double
    var duration: Double { prepare + flight }
    init(from:CGPoint, to:CGPoint, scale:CGFloat, ceiling:CGFloat) {
        self.from = from
        self.to = to
        let rise = max(0,to.y-from.y)
        prepare = 0.14 + min(0.10,rise/(2200*scale))
        flight = min(0.80,0.23 + sqrt(rise/(1250*scale)) + abs(to.x-from.x)/(950*scale))
        arc = min(max(0,ceiling-to.y), min(32*scale,8*scale+rise*0.09))
    }
    func point(_ t:Double) -> CGPoint {
        let u = min(1,max(0,(t-prepare)/flight))
        let ease = u*u*(3-2*u)
        let rise = to.y-from.y
        // A parabolic ascent, crest just above the sill and settle onto it.
        let lift = sqrt(max(0,rise+arc)), drop = sqrt(arc)
        let y = from.y + lift*lift - pow(lift-(lift+drop)*u,2)
        return CGPoint(x:from.x+(to.x-from.x)*ease,y:y)
    }
    func index(_ t:Double, frames:Int) -> Int {
        let phase = min(1,max(0,(t-prepare)/flight))
        let pose:Double
        if t < prepare { pose = 31 - 10*sin(.pi*t/prepare) }
        else { pose = 31 - 12*sin(.pi*phase) + 4*phase }
        return min(frames-1,max(0,Int((pose*Double(frames-1)/35).rounded())))
    }
}

// Calibrated in points at the canonical width. The offset is driven by
// acceleration with modest sustained air drag, integrated at <= 1/120 s.
struct FollowThrough {
    private struct Spring {
        var x=0.0, speed=0.0
        var bin=0
        mutating func advance(_ target:Double, _ frequency:Double, _ dt:Double) {
            speed += (frequency*frequency*(target-x)-1.25*frequency*speed)*dt
            x = min(1.3,max(-1.3,x+speed*dt))
            if abs(x)<0.21 { bin=0 }
            if abs(x)>0.39 { bin=x<0 ? -1:1 }
        }
    }
    private var hair=Spring(), cloth=Spring(), vertical=Spring()
    private var previous=CGVector.zero
    private var lastTime:Double?
    mutating func sample(_ velocity:CGVector, time:Double, scale:CGFloat) -> Int? {
        let dt = time-(lastTime ?? time)
        if lastTime == nil || dt>0.3 {
            self=Self()
            lastTime=time
            return nil
        }
        if dt>=0.002 {
            let vx=velocity.dx/scale, vy=velocity.dy/scale
            let ax=(vx-previous.dx)/dt, ay=(vy-previous.dy)/dt
            let n=Int(ceil(dt*120)), step=dt/Double(n)
            let drag=max(-1,min(1,-vx/950))
            let impulse=max(-3,min(3,-ax/5100))
            let heave=max(-2.2,min(2.2,-ay/6200-vy/1050))
            for _ in 0..<n {
                hair.advance(impulse+drag,24,step)
                cloth.advance(impulse*0.85+drag,14,step)
                vertical.advance(heave,18,step)
            }
            previous=CGVector(dx:vx,dy:vy)
            lastTime=time
        }
        if vertical.bin != 0 && abs(vertical.x)>max(abs(hair.x),abs(cloth.x))+0.12 {
            return vertical.bin>0 ? 8:9
        }
        let cell=(cloth.bin+1)*3+hair.bin+1
        return cell==4 ? nil : (cell>4 ? cell-1:cell)
    }
}

enum PetTouch {
    case head, shoulder, coat, leftShoe, rightShoe
    static func zone(x:CGFloat,y:CGFloat,seated:Bool) -> Self {
        if y >= (seated ? 0.57:0.765) { return .head }
        if y < (seated ? 0.30:0.28) { return x<0.5 ? .leftShoe:.rightShoe }
        if !seated && y>0.42 && abs(x-0.5)>0.089 { return .shoulder }
        return .coat
    }
    var reply:String {
        switch self {
        case .head: return "nuzzle"
        case .coat: return "greeting"
        case .shoulder: return "tuck"
        case .leftShoe: return "boot"
        case .rightShoe: return "leftboot"
        }
    }
}

// A short pause after moving into range is an invitation. Never pursue
// indefinitely, jump screens, or treat an unmoving pointer at startup as one.
struct Curiosity {
    var last:CGPoint?
    var target:CGPoint?
    var elapsed=0.0
    var cooldown=0.0
    mutating func reset(_ seconds:Double=0) {
        target=nil; elapsed=0
        cooldown=max(cooldown,seconds)
    }
    mutating func observe(_ cursor:CGPoint, frame:CGRect, area:CGRect, dt:Double, eligible:Bool) -> CGFloat? {
        cooldown=max(0,cooldown-dt)
        let old=last
        last=cursor
        let w=frame.width, dx=cursor.x-frame.midX
        guard eligible, cooldown<=0, let old, area.contains(cursor),
              abs(dx)>=1.43*w && abs(dx)<=3.7*w,
              cursor.y>=frame.minY, cursor.y<=frame.minY+1.8*frame.height else { reset();return nil }
        if let q=target, hypot(cursor.x-q.x,cursor.y-q.y)>10 {
            // Re-anchor while a slow movement continues, even below 3 pt/tick.
            target=cursor
            elapsed=0
        }
        if target==nil && hypot(cursor.x-old.x,cursor.y-old.y)>=3 { target=cursor }
        guard target != nil else { return nil }
        elapsed+=dt
        guard elapsed>=0.78 else { return nil }
        let travel=min(1.65*w,abs(dx)-w*0.94)
        reset(32)
        return frame.minX+(dx<0 ? -travel:travel)
    }
}

// Only the capped count survives a relaunch. No input history or timestamps are saved.
struct SocialState {
    static let key = "pet.contacts.v1"
    private let defaults: UserDefaults
    var contacts: Int

    init(defaults: UserDefaults) {
        self.defaults = defaults
        contacts = min(8, max(0, defaults.integer(forKey: Self.key)))
    }

    var lastCredit = -Double.infinity
    var away = 0.0
    var stage = 0
    var lastCursor: CGPoint?
    var bond: String { contacts >= 8 ? "親密" : contacts >= 3 ? "熟悉" : "初見" }
    var gazeX = 0.0, gazeY = 0.0, watching = 0.0
    mutating func rest() { away=0; stage=0 }
    mutating func contact(_ time:Double) {
        rest()
        guard time-lastCredit >= 4, contacts < 8 else { return }
        contacts += 1
        lastCredit = time
        defaults.set(contacts, forKey: Self.key)
    }
    mutating func lookIndex(dx:Double,dy:Double,dt:Double,phase:Double) -> Int {
        let rate = 1-exp(-dt*10)
        gazeX += (max(-1,min(1,dx))-gazeX)*rate
        gazeY += (max(-1,min(1,dy))-gazeY)*rate
        let blink = phase.truncatingRemainder(dividingBy:3.65)
        return (blink > 3.51 ? 45 : 0) + 9*(2+Int((gazeY*2).rounded())) + 4+Int((gazeX*4).rounded())
    }
}
