import Foundation

// Same companion rules as shared/rules.hpp. macOS stays standalone Swift and
// does not compile shared/. Platforms only pass coordinates and, later, draw bubbles.
enum DayPart {
    case night, morning, day, evening
}

enum Rules {
    static let morningStart = 6
    static let morningEnd = 10
    static let sleepyStart = 23
    static let sleepyEnd = 6
    static let eveningStart = 18
    static let lineCooldown = 6.0

    static func morningHour(_ hour: Int) -> Bool {
        hour >= morningStart && hour <= morningEnd
    }

    static func sleepyHour(_ hour: Int) -> Bool {
        hour >= sleepyStart || hour < sleepyEnd
    }

    static func dayPart(_ hour: Int) -> DayPart {
        if sleepyHour(hour) { return .night }
        if morningHour(hour) { return .morning }
        if hour >= eveningStart { return .evening }
        return .day
    }

    static func zoneName(_ zone: PetTouch) -> String {
        switch zone {
        case .head: return "head"
        case .shoulder: return "shoulder"
        case .coat: return "coat"
        case .leftShoe: return "leftShoe"
        case .rightShoe: return "rightShoe"
        }
    }
}

// 0.9 dialogue will call this. 0.8.4 only locks the rule: wait, and do not
// repeat any of the last three lines. pet.contacts.v1 is not consulted.
struct LineMemory {
    var last = "", prev = "", older = ""
    var cooldown = 0.0

    mutating func tick(_ dt: Double) {
        cooldown = max(0, cooldown - dt)
    }

    func recent(_ line: String) -> Bool {
        !line.isEmpty && (line == last || line == prev || line == older)
    }

    func allows(_ line: String) -> Bool {
        cooldown <= 0 && !recent(line)
    }

    mutating func remember(_ line: String) {
        older = prev
        prev = last
        last = line
        cooldown = Rules.lineCooldown
    }
}
