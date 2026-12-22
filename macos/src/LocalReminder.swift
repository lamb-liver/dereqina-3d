import AppKit

struct LocalReminder: Equatable {
    enum Kind: String {
        case rest, water, zzzBattery
        var title: String { Polish.reminderTitle(rawValue) }
        var glyph: String {
            switch self {
            case .rest: return "☕️"
            case .water: return "💧"
            case .zzzBattery: return "⚡️"
            }
        }
        var color: NSColor {
            switch self {
            case .rest: return .systemOrange
            case .water: return .systemTeal
            case .zzzBattery: return .systemYellow
            }
        }
        var banner: String {
            switch self {
            case .rest: return "該起來休息一下囉"
            case .water: return "記得補充水分"
            case .zzzBattery: return "手動估算已到回滿時間，請確認遊戲電量"
            }
        }
    }
    let kind: Kind
    let fireAt: Date
    var targetClock: String {
        DateFormatter.localizedString(from: fireAt,
            dateStyle: Calendar.current.isDateInToday(fireAt) ? .none : .short, timeStyle: .short)
    }
    static let kindKey = "pet.reminder.kind"
    static let fireKey = "pet.reminder.fireAt"

    static func load(_ defaults: UserDefaults) -> LocalReminder? {
        guard let raw = defaults.string(forKey: kindKey),
              let kind = Kind(rawValue: raw) else { return nil }
        let ts = defaults.double(forKey: fireKey)
        guard ts > 0 else { return nil }
        let date = Date(timeIntervalSince1970: ts)
        if date.timeIntervalSinceNow < -7200 {
            clear(defaults)
            return nil
        }
        return LocalReminder(kind: kind, fireAt: date)
    }
    func save(_ defaults: UserDefaults) {
        defaults.set(kind.rawValue, forKey: Self.kindKey)
        defaults.set(fireAt.timeIntervalSince1970, forKey: Self.fireKey)
    }
    static func clear(_ defaults: UserDefaults) {
        defaults.removeObject(forKey: kindKey)
        defaults.removeObject(forKey: fireKey)
    }
}

final class ManualEnergyInput: NSView, NSTextFieldDelegate {
    let field = NSTextField()
    private let status = NSTextField(wrappingLabelWithString: "")
    private(set) var reminder: LocalReminder?

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
        field.frame = NSRect(x: 0, y: 52, width: 140, height: 24)
        field.placeholderString = "例如 120"
        field.setAccessibilityLabel("目前電量")
        field.delegate = self
        status.frame = NSRect(x: 0, y: 0, width: 300, height: 48)
        addSubview(field)
        addSubview(status)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func controlTextDidChange(_ obj: Notification) { validate() }

    func validate() {
        let check = Polish.validateManualEnergy(field.stringValue, cancelled: false)
        guard check.ok else {
            reminder = nil
            status.stringValue = check.error
            status.textColor = .systemRed
            return
        }
        let now = Date()
        let due = LocalReminder(kind: .zzzBattery, fireAt: now.addingTimeInterval(check.minutesToFull * 60))
        reminder = due
        let clock = DateFormatter.localizedString(from: now, dateStyle: .none, timeStyle: .short)
        status.stringValue = "輸入時間 \(clock) · \(check.estimate)\n預計回滿 \(due.targetClock)"
        status.textColor = .secondaryLabelColor
    }
}
