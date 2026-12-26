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

    private static let frameTolerance = 0.003

    // An external pack authors its held loop at the declared rate. Only the
    // bundled loop has a second, slower performance after the initial reaction.
    static func heldFrame(time: Double, fps: Double, frames: Int, level: Int?, external: Bool) -> Int {
        let seconds = external ? time + frameTolerance : min(time, 2.4) + max(0, time - 2.4) * 0.36
        let count = level == nil ? frames : 24
        return (level ?? 0) * 24 + Int(seconds * fps) % count
    }

    // When a 30 Hz blend ends halfway through a pose, starting a full 15 Hz
    // interval here would keep that pose on screen for 100 ms.
    static func firstRestDelay(time: Double) -> Double {
        let period = 1.0 / 15
        let remaining = period - time.truncatingRemainder(dividingBy: period)
        return remaining <= frameTolerance ? period + remaining : max(frameInterval, remaining)
    }

    static func sample(_ clip: PackClipSpec, time: Double, phase: Int, stretchLimit: Int?,
                       alignFrames: Bool = false) -> (index: Int, finished: Bool) {
        // Stretch holds the last usable frame for 320 ms and then runs backwards.
        if let limit = stretchLimit, limit >= 0 {
            let end = Double(limit)
            let t = time * clip.fps
            let last = 2 * end + 0.32 * clip.fps
            return (Int(max(0, min(end, min(t, last - t))).rounded()), t >= last)
        }
        // A slightly early 30 Hz tick can hold a 15 fps step for three ticks
        // and the next for one. Allow 3 ms on frame selection only. Movement
        // and completion still use the unmodified clock.
        let presentation = alignFrames ? time + frameTolerance : time
        if clip.loop {
            let t = presentation.truncatingRemainder(dividingBy: clip.duration)
            return ((phase + Int(t * clip.fps)) % clip.frames, false)
        }
        return (min(clip.frames - 1, Int(presentation * clip.fps)), time >= clip.duration)
    }
}

extension PackClipSpec {
    var duration: Double { Double(frames) / max(1, fps) }
}
