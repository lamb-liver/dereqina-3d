import Foundation
import CoreGraphics

enum CompanionSchedule {
    static let scanInterval: Double = 1.0
    static let frameInterval: Double = 1.0 / 30.0
    static func trackingDrag(pressed: Bool, tracking: Bool, cursor: CGPoint, window: CGRect) -> Bool {
        pressed && (tracking || window.insetBy(dx: -16, dy: -16).contains(cursor))
    }
    static func seatInterval(still: Double, landing: Bool, dragging: Bool) -> Double {
        if dragging || still < 0.4 { return 0.05 }
        if landing { return 0.08 }
        return still < 3.0 ? 0.25 : 0.65
    }

    // A hidden pet needs no polling until a new deadline can change its state.
    static func activityDelay(now: Date, snooze: Date?, reminder: Date?, temporaryPass: Date?) -> Double? {
        let delay: Double
        if snooze == .distantFuture {
            let remaining = reminder?.timeIntervalSince(now) ?? 0
            guard remaining > 0 || temporaryPass != nil else { return nil }
            delay = remaining > 0 ? max(0.05, remaining) : .infinity
        } else if let end = snooze {
            let left = max(0.05, end.timeIntervalSince(now))
            delay = max(0.05, left - 60 * (ceil(left / 60) - 1))
        } else {
            delay = scanInterval
        }
        return min(delay, temporaryPass.map { max(0.05, $0.timeIntervalSince(now)) } ?? delay)
    }

    // Sampling frequency is independent of elapsed animation time.
    static func frameRate(state: PetState, lowPower: Bool, held: Bool, interactive: Bool,
                          drop: DropPlan?, time: Double, actionFPS: Double?, restFPS: Double?) -> Double {
        if !held {
            if state == .hopping { return lowPower ? 24 : 30 }
            if state.inDescent {
                guard lowPower, let drop else { return 30 }
                if time >= drop.contactTime + drop.compression { return 20 }
                return drop.topSpeed <= 680 && drop.height >= 140 ? 24 : 30
            }
        }
        if lowPower { return 8 }
        if interactive { return 30 }
        if state == .action, !held, let actionFPS { return min(30, max(8, actionFPS)) }
        return restFPS ?? 30
    }

    static func sample(_ clip: PackClipSpec, time: Double, phase: Int, stretchLimit: Int?) -> (index: Int, finished: Bool) {
        // Stretch holds the last usable frame for 320 ms and then runs backwards.
        if let limit = stretchLimit, limit >= 0 {
            let end = Double(limit)
            let t = time * clip.fps
            let last = 2 * end + 0.32 * clip.fps
            return (Int(max(0, min(end, min(t, last - t))).rounded()), t >= last)
        }
        if clip.loop {
            let t = time.truncatingRemainder(dividingBy: clip.duration)
            return ((phase + Int(t * clip.fps)) % clip.frames, false)
        }
        return (min(clip.frames - 1, Int(time * clip.fps)), time >= clip.duration)
    }
}

extension PackClipSpec {
    var duration: Double { Double(frames) / max(1, fps) }
}

enum PetState: String {
    case idle, startWalk, walk, stopWalk, action, sitDown, perched, rising, hopping, falling, landing

    var walking: Bool { self == .startWalk || self == .walk || self == .stopWalk }
    var inDescent: Bool { self == .falling || self == .landing }

    enum ActionRoute { case ignore, queue, brake, rise, drop, play }

    // A new request never restarts the current gesture or interrupts a landing.
    func route(repeating: Bool, seated: Bool, hopping: Bool) -> ActionRoute {
        if self == .action { return repeating ? .ignore : .queue }
        if walking { return .brake }
        if inDescent || self == .rising { return .queue }
        if seated { return .rise }
        if hopping { return .drop }
        return .play
    }
}
