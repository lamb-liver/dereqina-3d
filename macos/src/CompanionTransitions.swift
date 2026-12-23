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
