import Foundation
import CoreGraphics

// Read legacy keys without eagerly rewriting preferences on launch.
enum DesktopFlag: String {
    case showCloseButton
    case emotesEnabled
    case lifeEnabled
    case strokesEnabled
    case lockClickThrough
    case followAllSpaces
    case pinned = "pet.pinned"
    case explore = "pet.explore"
    case approachCursor = "pet.approachCursor"
    case seekSill = "pet.seekSill"
    case responses = "pet.responses"
    case hoverChrome = "pet.hoverChrome"
    case reduceMotion = "pet.reduceMotion"
    case companionOnly = "pet.companionOnly"
    case avoidFullscreen = "pet.avoidFullscreen"
    case batterySaver = "pet.batterySaver"
    case freeRoamDesktop = "pet.freeRoamDesktop"

    func stored(in defaults: UserDefaults) -> Bool? {
        defaults.object(forKey: rawValue) as? Bool
    }

    func read(_ defaults: UserDefaults) -> Bool {
        if self == .freeRoamDesktop { return defaults.bool(forKey: rawValue) }
        if let value = stored(in: defaults) { return value }
        switch self {
        case .approachCursor, .seekSill: return DesktopFlag.explore.read(defaults)
        case .showCloseButton, .lockClickThrough, .reduceMotion, .companionOnly: return false
        default: return true
        }
    }

    func save(_ value: Bool, to defaults: UserDefaults) {
        defaults.set(value, forKey: rawValue)
    }
}

enum AppRule: String, CaseIterable {
    case automatic, quiet, hide, rest
    var title: String {
        switch self {
        case .automatic: return "沿用預設（移除規則）"
        case .quiet: return "前景時安靜穿透"
        case .hide: return "前景時收起"
        case .rest: return "避開所在螢幕"
        }
    }
    static func save(_ rules: [String: AppRule], to defaults: UserDefaults, legacyGames: Set<String>? = nil) {
        defaults.set(rules.mapValues { $0.rawValue }, forKey: "appRules.v1")
        if let legacyGames { defaults.set(legacyGames.sorted(), forKey: "extraGameIDs") }
    }

    static func load(_ prefs: UserDefaults) -> [String:AppRule] {
        if let records = prefs.dictionary(forKey: "appRules.v1") as? [String:String] {
            return records.compactMapValues { AppRule(rawValue: $0) }.filter { $0.value != .automatic }
        }
        var rules = [String:AppRule]()
        for id in prefs.stringArray(forKey: "extraGameIDs") ?? [] { rules[id.lowercased()] = .rest }
        return rules
    }
}

struct HomePosition: Equatable {
    let key: String
    let fraction: CGFloat
    init(key: String, fraction: CGFloat) {
        self.key = key
        self.fraction = fraction.isFinite ? min(1,max(0,fraction)) : 0.5
    }
    init?(_ raw: Any?) {
        guard let pair = raw as? [String:Any],
              let key = pair["screen"] as? String, !key.isEmpty,
              let x = pair["x"] as? Double, x.isFinite else { return nil }
        self.init(key:key, fraction:CGFloat(x))
    }
    var record: [String:Any] { ["screen":key, "x":Double(fraction)] }
}

// A user bookmark and a launch location have different lifetimes. Keep the
// old preferences untouched for downgrade. An empty record is a valid reset.
struct PositionMemory: Equatable {
    static let key = "positions.v1"
    var fixed: HomePosition?
    var recent: HomePosition?
    var preferred: HomePosition? { recent ?? fixed }

    static func load(_ prefs: UserDefaults) -> Self {
        if let saved = prefs.dictionary(forKey:key) {
            return Self(fixed:HomePosition(saved["fixed"]), recent:HomePosition(saved["recent"]))
        }
        let legacy = HomePosition(prefs.dictionary(forKey:"manualHome"))
        let initial = Self(fixed:legacy, recent:legacy)
        initial.save(prefs)
        return initial
    }
    func save(_ prefs: UserDefaults) {
        var saved = [String:Any]()
        saved["fixed"] = fixed?.record
        saved["recent"] = recent?.record
        prefs.set(saved, forKey:Self.key)
    }
}

enum CompanionMode: String, CaseIterable {
    case free, stay, quiet

    func save(_ defaults: UserDefaults) {
        defaults.set(rawValue, forKey: "companionMode")
        defaults.set(self == .quiet, forKey: "quietCompanion")
    }

    static func load(_ defaults: UserDefaults) -> Self {
        if let value = defaults.string(forKey: "companionMode"), let mode = Self(rawValue: value) { return mode }
        return defaults.bool(forKey: "quietCompanion") ? .quiet : .free
    }

    var title: String {
        switch self {
        case .free: return "自由活動"
        case .stay: return "原地陪伴"
        case .quiet: return "安靜陪伴"
        }
    }
    var hint: String {
        switch self {
        case .free: return "自行散步、拜訪窗沿，也會做小動作。"
        case .stay: return "留在原處，保留小動作與滑動摸頭。坐下後會跟著窗沿。"
        case .quiet: return "暫停自主活動與滑動摸頭。仍可點擊、拖曳或從選單互動。"
        }
    }
}

enum CompanionStatus: Equatable {
    case snoozed(Date), appHidden, avoiding, resting, seated, active(CompanionMode)

    var interactive: Bool {
        switch self {
        case .active, .seated: return true
        default: return false
        }
    }
    var title: String {
        switch self {
        case .snoozed: return "已收起"
        case .appHidden: return "依 App 規則收起"
        case .avoiding: return "遊戲避讓中"
        case .resting: return "副螢幕休息"
        case .seated: return "坐在窗沿"
        case .active(let mode): return mode.title
        }
    }
    var shortTitle: String {
        switch self {
        case .snoozed(let end): return end == .distantFuture ? "已收起" : "收起 \(max(1, Int(ceil(end.timeIntervalSinceNow / 60)))) 分"
        case .appHidden: return "已避讓"
        case .avoiding: return "避讓中"
        case .resting: return "休息中"
        case .seated: return "窗沿"
        case .active(let mode): return String(mode.title.prefix(2))
        }
    }
}


struct PetSizes {
    static let range = 108...216
    static let presets = [108,144,180,216]
    static let legacy = [108,144,216]
    static let key = "petWidthsByDisplay.v1"
    static let baseKey = "petWidthFallback.v1"
    private(set) var fallback = 144
    private(set) var widths: [String:Int] = [:]

    static func load(_ prefs:UserDefaults) -> PetSizes {
        var result = PetSizes()
        let saved = prefs.integer(forKey:baseKey)
        if range.contains(saved) { result.fallback = saved }
        else if let old = prefs.object(forKey:"sizeIndex") as? Int, legacy.indices.contains(old) {
            result.fallback = legacy[old]
        }
        for (id,value) in prefs.dictionary(forKey:key) ?? [:] {
            if !id.isEmpty, let pt = value as? Int, range.contains(pt) { result.widths[id] = pt }
        }
        return result
    }
    func width(_ id:String?) -> Int {
        id.flatMap { widths[$0] } ?? fallback
    }
    mutating func set(_ value:Int, for id:String?) {
        let pt = min(Self.range.upperBound,max(Self.range.lowerBound,value))
        if let id, !id.isEmpty { widths[id] = pt } else { fallback = pt }
    }
    func save(_ prefs: UserDefaults) {
        prefs.set(fallback,forKey:Self.baseKey)
        prefs.set(widths,forKey:Self.key)
    }
    static var frameWidth = 288
    static var frameHeight = 312
    static func size(_ width:Int) -> NSSize {
        let w = CGFloat(width)
        let fw = CGFloat(max(1, frameWidth)), fh = CGFloat(max(1, frameHeight))
        return NSSize(width:w,height:(w*fh/fw).rounded())
    }
    static func adopt(_ manifest: PackManifest) {
        frameWidth = manifest.frameWidth
        frameHeight = manifest.frameHeight
    }
}
