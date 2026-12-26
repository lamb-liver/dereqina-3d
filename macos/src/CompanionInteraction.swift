import Foundation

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

struct PettingDetector {
    var active = false
    var travel = 0.0, began = 0.0, lastX = 0.0, lastY = 0.0, lastReaction = -Double.infinity
    var turns = 0
    var lastSign = 0.0
    mutating func interrupt() { active = false; travel = 0; turns = 0; lastSign = 0 }
    mutating func sample(nx: Double, ny: Double, now: Double, overBody: Bool, buttonsDown: Bool, seated: Bool = false) -> String? {
        let minY = seated ? 0.50 : 0.52
        if buttonsDown || !overBody || ny < minY || ny > 0.995 || nx < 0.08 || nx > 0.92 {
            interrupt()
            return nil
        }
        if now - lastReaction < 2.4 { return nil }
        if !active {
            active = true
            began = now
            lastX = nx
            lastY = ny
            travel = 0
            turns = 0
            lastSign = 0
            return nil
        }
        let dx = nx - lastX, dy = ny - lastY
        let step = hypot(dx, dy)
        if step < 0.004 { return nil }
        travel += step
        let sign = dx == 0 ? lastSign : (dx > 0 ? 1.0 : -1.0)
        if lastSign != 0 && sign != 0 && sign != lastSign { turns += 1 }
        if sign != 0 { lastSign = sign }
        lastX = nx
        lastY = ny
        if now - began > 2.8 { interrupt(); return nil }
        // Head width is ~0.19 of the panel; a short hover sweep should count.
        if travel < 0.12 || (turns < 1 && travel < 0.14) { return nil }
        interrupt()
        lastReaction = now
        let nuzzleY = seated ? 0.56 : 0.74
        return ny >= nuzzleY ? "nuzzle" : "greeting"
    }
}

enum PetTouch: String {
    case head, shoulder, coat, leftShoe, rightShoe, beret
    static func zone(x:CGFloat,y:CGFloat,seated:Bool, zones: HitZones = HitZones()) -> Self {
        if zones.hasBeret, let brim = seated ? zones.seatBeretY : zones.standBeretY, y >= brim { return .beret }
        if y >= (seated ? zones.seatHeadY : zones.standHeadY) { return .head }
        if y < (seated ? zones.seatShoeY : zones.standShoeY) { return x<0.5 ? .leftShoe:.rightShoe }
        if !seated && y>zones.shoulderY && abs(x-0.5)>zones.shoulderX { return .shoulder }
        return .coat
    }
    static func fromName(_ name: String) -> Self {
        switch name {
        case "head": return .head
        case "beret": return .beret
        case "shoulder": return .shoulder
        case "leftShoe": return .leftShoe
        case "rightShoe": return .rightShoe
        default: return .coat
        }
    }
    static func zone(x:CGFloat,y:CGFloat,seated:Bool, pack: PetPack) -> (PetTouch, String) {
        if !pack.characterZones.isEmpty {
            if let hit = matchCharacterZone(x: x, y: y, seated: seated, zones: pack.characterZones) {
                return (hit.action == "headPat" ? .head : fromName(hit.name), hit.dialogue.isEmpty ? hit.name : hit.dialogue)
            }
            return (.coat, "coat")
        }
        let touch = zone(x: x, y: y, seated: seated, zones: pack.hitZones)
        return (touch, touch.name)
    }
    var reply:String {
        switch self {
        case .head: return "nuzzle"
        case .beret: return "nuzzle"
        case .coat: return "greeting"
        case .shoulder: return "tuck"
        case .leftShoe: return "boot"
        case .rightShoe: return "leftboot"
        }
    }
    var name: String {
        switch self {
        case .head: return "head"
        case .beret: return "beret"
        case .shoulder: return "shoulder"
        case .coat: return "coat"
        case .leftShoe: return "leftShoe"
        case .rightShoe: return "rightShoe"
        }
    }
    // Hat and hair share the same pat/stroke band. Dialogue still uses `name`.
    var isHeadPat: Bool { self == .head || self == .beret }
}

// Drag callbacks and scheduled samples share one monotonic timeline.
struct PointerDwell {
    private var previous: Double?
    private(set) var duration = 0.0

    mutating func sample(at now: Double, inside: Bool) {
        guard inside else { self = PointerDwell(); return }
        if let previous {
            duration += min(0.1, max(0, now - previous))
        }
        previous = now
    }
}

struct ClickCandidate {
    let zone: PetTouch
    let pressed: Double
    let matchingSecond: Bool

    func count(reported: Int, released: Double, interval: Double) -> Int? {
        guard (1...2).contains(reported), (0...interval).contains(released - pressed) else { return nil }
        return reported == 2 && matchingSecond ? 2 : 1
    }
}

// One recognizer for mouse-down, drag callbacks and periodic hover samples.
// A press can be won by a stroke or a drag, never both.
struct CompanionInteraction {
    enum Reply { case head(String), body(String) }
    private var head = HeadStroke()
    private var body = PettingDetector()
    private var dwell = PointerDwell()
    private var hoverAfter = -Double.infinity
    private(set) var wonStroke = false
    private(set) var moved = false

    static func headLimit(width: CGFloat) -> CGFloat { min(26, max(16.5, 22 * width / 144)) }

    func awaitingReturn(at now: Double) -> Bool { head.awaitingReturn(at:now) }

    mutating func interrupt() {
        head.interrupt()
        body.interrupt()
        dwell = PointerDwell()
    }

    mutating func begin() {
        interrupt()
        wonStroke = false
        moved = false
    }

    mutating func finish(at now: Double) {
        begin()
        hoverAfter = now + 0.3
    }

    mutating func startsDrag(dx: CGFloat, dy: CGFloat, width: CGFloat, allowHead: Bool) -> Bool {
        guard !wonStroke, Polish.dragExceeded(dx: dx, dy: dy) else { return false }
        moved = true
        let distance = hypot(dx, dy)
        return !allowHead || distance > Self.headLimit(width:width) ||
            (distance > 6 && abs(dy) > abs(dx) + 2)
    }

    mutating func sample(x: CGFloat, y: CGFloat, seated: Bool, now: Double,
                         pressed: Bool, lowPower: Bool, speed: Double) -> Reply? {
        guard !wonStroke, pressed || (!lowPower && now >= hoverAfter) else {
            interrupt()
            return nil
        }
        dwell.sample(at:now, inside:true)
        let onHead = seated ? (0.56...0.82).contains(y) : (0.74...0.99).contains(y)
        if onHead {
            // A one-way pass over the head must remain available for dragging.
            body.interrupt()
            guard let reply = head.sample(x:x,at:now) else { return nil }
            wonStroke = pressed
            return .head(reply)
        }
        head.interrupt()
        guard Polish.pettingAllowed(enabled:true,buttonsDown:false,draggingExternal:false,
                                    cursorSpeed:speed,dwell:dwell.duration) else {
            body.interrupt()
            return nil
        }
        guard let reply = body.sample(nx:x,ny:y,now:now,overBody:true,buttonsDown:false,seated:seated)
            else { return nil }
        wonStroke = pressed
        return .body(reply)
    }
}
