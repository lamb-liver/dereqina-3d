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
    static let repeatTapWindow = 3.0
    static let repeatTapCount = 3
    static let holdResigned = 6.0
    static let heldPoseDelay = 0.12

    static func lineGroups(_ event: String) -> [String] {
        var groups = [event]
        if event == "leftShoe" || event == "rightShoe" { groups.append("shoe") }
        groups.append("general")
        return groups
    }

    static func validClock(_ hour: Int, _ minute: Int) -> Bool {
        (0...23).contains(hour) && (0...59).contains(minute)
    }

    static func morningHour(_ hour: Int) -> Bool {
        hour >= morningStart && hour <= morningEnd
    }

    // 06:00–10:59. Minutes only document the inclusive clock; the hour still decides.
    static func morningHour(_ hour: Int, minute: Int) -> Bool {
        validClock(hour, minute) && morningHour(hour)
    }

    static func sleepyHour(_ hour: Int) -> Bool {
        hour >= sleepyStart || hour < sleepyEnd
    }

    // 23:00–05:59.
    static func sleepyHour(_ hour: Int, minute: Int) -> Bool {
        validClock(hour, minute) && sleepyHour(hour)
    }

    static func dayPart(_ hour: Int) -> DayPart {
        if sleepyHour(hour) { return .night }
        if morningHour(hour) { return .morning }
        if hour >= eveningStart { return .evening }
        return .day
    }

    static func dayPart(_ hour: Int, minute: Int) -> DayPart {
        validClock(hour, minute) ? dayPart(hour) : .day
    }

    // First morning meeting of the local calendar day. Same-day relaunch stays quiet.
    static func morningGreetDue(hour: Int, minute: Int, today: String, lastGreeted: String) -> Bool {
        morningHour(hour, minute: minute) && !today.isEmpty && today != lastGreeted
    }

    // Reminder occupies the bubble. Return and morning greetings wait.
    static func reminderHoldsSpeech(due: Bool, bannerVisible: Bool) -> Bool {
        due || bannerVisible
    }

    // Night uses the existing drowsy and stretch clips; no new sleep pose.
    static func awayDrowsyAfter(hour: Int) -> Double {
        sleepyHour(hour) ? 90 : 120
    }

    static func returnClip(contacts: Int, poses: Bool) -> String {
        if !poses { return "look" }
        if contacts >= 8 { return "nuzzle" }
        if contacts >= 3 { return "greeting" }
        return "look"
    }
}

// One grab session picks a single event from the current situation.
// Lift already spoken skips a second line. Perch wins over drop.
struct GrabSpeech {
    var began = -Double.infinity
    var active = false
    var liftSpoken = false

    mutating func begin(_ now: Double) {
        began = now
        active = true
        liftSpoken = false
    }

    mutating func noteLift(_ spoken: Bool) {
        if spoken { liftSpoken = true }
    }

    mutating func end() {
        active = false
        liftSpoken = false
        began = -Double.infinity
    }

    func heldFor(_ now: Double) -> Double { active ? now - began : 0 }
    func resigned(_ now: Double) -> Bool { active && heldFor(now) >= Rules.holdResigned }
    func shortGrab(_ now: Double) -> Bool { !resigned(now) }

    func holdEvent(_ now: Double) -> String? {
        guard active else { return nil }
        if resigned(now) { return "hold" }
        if !liftSpoken && heldFor(now) >= Rules.heldPoseDelay { return "struggle" }
        return nil
    }

    func releaseEvent(perched: Bool, now: Double) -> String? {
        guard active else { return nil }
        _ = now
        return perched ? "perch" : "drop"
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

// Count confirmed single taps of the same zone. Double-click and drag reset
// the streak so stretch never races a complaint line.
struct TapRepeat {
    var zone = ""
    var count = 0
    var last = -Double.infinity

    mutating func reset() {
        zone = ""
        count = 0
        last = -Double.infinity
    }

    mutating func note(_ next: String, now: Double) -> Bool {
        if count > 0 && next == zone && now - last <= Rules.repeatTapWindow {
            count += 1
        } else {
            zone = next
            count = 1
        }
        last = now
        return count >= Rules.repeatTapCount
    }
}

// The raw-string delimiters let C++ embed the same versioned resource.
struct Dialogue {
    private let builtIn: [[String]]
    private var custom: [[String]]?
    private var packDefault: [[String]]?
    private var zoneEvents: [String] = []
    private var defaults: [[String]] { packDefault ?? builtIn }
    private var rows: [[String]] { custom ?? defaults }
    var usingCustom: Bool { custom != nil }
    var template: String {
        let lines: [String]
        if defaults.isEmpty {
            let keys = ["general"] + zoneEvents.filter { $0 != "general" }
            lines = keys.map { "#\($0)|*|請填寫台詞" }
        } else {
            lines = defaults.map { $0.joined(separator: "|") }
        }
        return "# UTF-8　事件|時段|台詞　每行一句，行首加 # 可停用。\n" +
        "# 時段：*、morning、day、evening、night。general 是備用句。儲存後選「重新載入台詞」。\n" +
        lines.joined(separator: "\n") + "\n"
    }

    private(set) var loadIssue = ""
    mutating func restore() { custom = nil; loadIssue = "" }

    mutating func usePackDefault(_ text: String, builtin: Bool, events: [String]) {
        var seen = Set<String>()
        zoneEvents = events
            .filter { !$0.contains("|") && !$0.contains(where: { $0.isNewline }) && seen.insert($0).inserted }
        let parsed = text.split(whereSeparator: { $0.isNewline }).map {
            $0.split(separator: "|").map(String.init)
        }.filter { $0.count == 3 }
        packDefault = builtin && parsed.isEmpty ? nil : parsed
    }

    mutating func load(_ url: URL) -> Bool {
        restore()
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        loadIssue = "dialogue.txt 無法讀取、超過 64 KiB 或非 UTF-8"
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) <= 65536,
              let data = try? Data(contentsOf: url), data.count <= 65536,
              var text = String(data: data, encoding: .utf8) else { return false }
        if text.first == "\u{feff}" { text.removeFirst() }
        let events = Set(builtIn.map { $0[0] } + defaults.map { $0[0] } + zoneEvents + ["general"])
        var result: [[String]] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for (index, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r"))
            if line.isEmpty || line.hasPrefix("#") { continue }
            let fields = line.components(separatedBy: "|")
            let prefix = "dialogue.txt 第 \(index + 1) 行 · "
            guard fields.count == 3 else { loadIssue = prefix + "需要三欄"; return false }
            guard events.contains(fields[0]) else { loadIssue = prefix + "未知事件"; return false }
            guard fields[1] == "*" || DayPart(rawValue: fields[1]) != nil
            else { loadIssue = prefix + "無效時段"; return false }
            guard !fields[2].isEmpty, fields[2].utf8.count <= 96,
                  !fields[2].unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 })
            else { loadIssue = prefix + "台詞空白、超過 96 位元組或含控制字元"; return false }
            result.append(fields)
        }
        loadIssue = ""
        if result.isEmpty {
            if defaults.isEmpty && text.contains("#") { return true }
            loadIssue = "dialogue.txt 沒有有效台詞"
            return false
        }
        custom = result
        return true
    }
    private var memory = LineMemory()
    private var lastShown = -Double.infinity

    init(source: String) {
        builtIn = source.split(whereSeparator: { $0.isNewline }).map {
            $0.split(separator: "|").map(String.init)
        }.filter { $0.count == 3 }
    }

    func candidate(_ event: String, hour: Int, now: Double) -> String? {
        guard now - lastShown >= Rules.lineCooldown else { return nil }
        let period = Rules.dayPart(hour).rawValue
        for group in Rules.lineGroups(event) {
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
