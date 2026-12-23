import Foundation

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

enum CompanionTransitions {
    // The last pat pose matches perch[23]. Continue on the next native frame.
    static func perchPhase(completedPat: Bool, builtIn: Bool, frames: Int) -> Int {
        completedPat && builtIn && frames > 24 ? 24 : 0
    }
}

extension CompanionTransitions {
    // Local minima of the rendered difference to seatpat[0]. Wait at most
    // six native frames, including when entered late in the seated cycle.
    static func framesUntilPat(from index: Int) -> Int {
        guard (0..<75).contains(index) else { return 0 }
        let next = [0, 12, 25, 37, 50, 63, 75].first { $0 >= index } ?? index
        return next - index <= 6 ? next - index : 0
    }
}

extension CompanionTransitions {
    enum Exit { case direct, briefBlend, finish }

    // Built-in ranges are zero-based. Reserve the final three or four frames
    // for the return pose. Outside the neutral ranges use a bounded transition.
    static func exit(_ clip: String, frame: Int, builtIn: Bool) -> Exit {
        guard builtIn else { return .briefBlend }
        let neutralEnd: Int, tail: Int
        switch clip {
        case "nuzzle":   (neutralEnd, tail) = (3, 29)
        case "tuck":     (neutralEnd, tail) = (5, 53)
        case "greeting": (neutralEnd, tail) = (3, 56)
        case "look":     (neutralEnd, tail) = (7, 60)
        case "stretch":  (neutralEnd, tail) = (2, 65)
        case "drowsy":   (neutralEnd, tail) = (6, 86)
        default: return .briefBlend
        }
        if frame >= tail { return .finish }
        return frame <= neutralEnd ? .direct : .briefBlend
    }
}
