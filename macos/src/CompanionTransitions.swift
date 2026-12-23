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
