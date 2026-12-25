import Foundation
import CoreGraphics

// Same companion rules as shared/rules.hpp. macOS stays standalone Swift and
// does not compile shared/. Platforms only pass coordinates and, later, draw bubbles.
enum DayPart: String {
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
}

// Wait between lines and do not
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

// The raw-string delimiters let C++ embed the same versioned resource.
struct Dialogue {
    private let rows: [[String]]
    private var memory = LineMemory()
    private var lastShown = -Double.infinity

    init(source: String) {
        rows = source.split(whereSeparator: { $0.isNewline }).map {
            $0.split(separator: "|").map(String.init)
        }.filter { $0.count == 3 }
    }

    func candidate(_ event: String, hour: Int, now: Double) -> String? {
        guard now - lastShown >= Rules.lineCooldown else { return nil }
        let period = Rules.dayPart(hour).rawValue
        var groups = [event]
        if event == "leftShoe" || event == "rightShoe" { groups.append("shoe") }
        groups.append("general")
        for group in groups {
            let choices = rows.filter {
                $0[0] == group && ($0[1] == "*" || $0[1] == period) && !memory.recent($0[2])
            }
            if let row = choices.randomElement() { return row[2] }
        }
        return nil
    }

    mutating func shown(_ text: String, now: Double) {
        memory.remember(text)
        lastShown = now
    }

    static func origin(pet: CGRect, size: CGSize, area: CGRect, toolbar: CGRect?) -> CGPoint? {
        for x in [pet.maxX + 6, pet.minX - size.width - 6] {
            let y = min(area.maxY - size.height - 2, pet.minY + pet.height * 0.74)
            let box = CGRect(origin: CGPoint(x: x, y: y), size: size)
            if area.contains(box) && toolbar?.intersects(box) != true { return box.origin }
        }
        return nil
    }
}
