import Foundation
import CoreGraphics

struct ActivityWindow {
    let pid: pid_t
    let bounds: CGRect
    let opaque: Bool
    var game: Bool
    var id: CGWindowID = 0
    var onScreen = true
    var layer = 0
}

enum WindowScan {
    // Ledges use AppKit coordinates and include only visible, normal-layer windows.
    static func ledge(_ w: NSDictionary, top: CGFloat, excluding own: [CGWindowID]) -> (CGWindowID, CGRect)? {
        guard (w[kCGWindowIsOnscreen] as? NSNumber)?.boolValue != false,
              (w[kCGWindowLayer] as? NSNumber)?.intValue == 0,
              let id = (w[kCGWindowNumber] as? NSNumber)?.uint32Value, !own.contains(id),
              ((w[kCGWindowAlpha] as? NSNumber)?.doubleValue ?? 1) > 0.05,
              let bounds = w[kCGWindowBounds] as? NSDictionary,
              let box = CGRect(dictionaryRepresentation: bounds),
              box.width >= 90, box.height >= 48 else { return nil }
        return (id, CGRect(x: box.minX, y: top - box.maxY, width: box.width, height: box.height))
    }

    static func activity(_ w: NSDictionary, excluding ownPID: pid_t) -> ActivityWindow? {
        guard let pid = (w[kCGWindowOwnerPID] as? NSNumber)?.int32Value, pid != ownPID,
              let layer = (w[kCGWindowLayer] as? NSNumber)?.intValue, layer >= 0,
              let bounds = w[kCGWindowBounds] as? NSDictionary,
              let box = CGRect(dictionaryRepresentation: bounds),
              box.width >= 12, box.height >= 12,
              let id = (w[kCGWindowNumber] as? NSNumber)?.uint32Value else { return nil }
        let alpha = (w[kCGWindowAlpha] as? NSNumber)?.doubleValue ?? 1
        guard alpha > 0.02 else { return nil }
        return ActivityWindow(
            pid: pid, bounds: box, opaque: layer == 0 && alpha >= 0.99,
            game: false, id: id,
            onScreen: (w[kCGWindowIsOnscreen] as? NSNumber)?.boolValue ?? false,
            layer: layer
        )
    }
}

struct GameCache<Identity: Equatable> {
    struct Entry {
        let owner: Identity
        var window: CGWindowID?
        let ready: Bool
        let bundleID: String
        let automatic: Bool
    }
    private var entries = [pid_t: Entry]()
    mutating func invalidate(_ pid: pid_t) { entries[pid] = nil }
    mutating func retainOwners(_ owners: [pid_t: Bool]) {
        entries = entries.filter { owners[$0.key] != nil }
    }
    mutating func lookup(
        _ pid: pid_t, window: CGWindowID?, extra: Set<String>,
        resolve: () -> Identity?, alive: (Identity) -> Bool, ready: (Identity) -> Bool,
        classify: (Identity) -> (String, Bool)
    ) -> Bool {
        if let hit = entries[pid], window != nil, hit.window == window,
           hit.ready || !ready(hit.owner) {
            return hit.automatic || extra.contains(hit.bundleID)
        }
        guard let owner = resolve(), alive(owner) else { invalidate(pid); return false }
        let launched = ready(owner)
        if var hit = entries[pid], hit.ready == launched, hit.owner == owner {
            hit.window = window
            entries[pid] = hit
            return hit.automatic || extra.contains(hit.bundleID)
        }
        let (id, automatic) = classify(owner)
        entries[pid] = Entry(owner: owner, window: window, ready: launched, bundleID: id, automatic: automatic)
        return automatic || extra.contains(id)
    }
}

struct GameShield {
    static func isGame(id: String, name: String, path: String, category: String, extra: Set<String>) -> Bool {
        let id = id.lowercased(), path = path.lowercased()
        return extra.contains(id)
            || category.lowercased().hasPrefix("public.app-category.games")
            || category.lowercased().hasSuffix("-games")
            || gamePaths.contains(where: { path.contains($0) })
            || knownIDs.contains(id)
            || knownNames.contains(name.lowercased())
    }
    static let knownIDs: Set<String> = [
        "com.riotgames.leagueoflegends", "com.riotgames.league.teamfighttactics",
        "com.riotgames.leagueoflegends.gameclient",
        "com.hoyoverse.nap", "com.mihoyo.nap"
    ]
    static let knownNames: Set<String> = [
        "league of legends", "tftclient-mac-shipping",
        "zenless zone zero", "zenlesszonezero", "絕區零", "绝区零"
    ]
    static let gamePaths = ["/steamapps/common/"]
    static let playCoverPath = "/library/containers/io.playcover.playcover/applications/"
    static let nearFullscreenCoverage = 0.985

    static func isPlayCoverApp(path: String) -> Bool {
        path.lowercased().contains(playCoverPath)
    }

    static func coversNearlyFullScreen(_ intersection: CGRect, display: CGRect) -> Bool {
        let displayArea = display.width * display.height
        guard displayArea > 0 else { return false }
        return (intersection.width * intersection.height) >= displayArea * nearFullscreenCoverage
    }
    static let systemOwners: Set<String> = [
        "com.apple.finder", "com.apple.dock", "com.apple.controlcenter",
        "com.apple.systemuiserver", "com.apple.notificationcenterui",
        "com.apple.loginwindow", "com.apple.screencaptureui",
        "com.apple.spotlight", "com.apple.windowmanager"
    ]

    static func exposed(_ rect: CGRect, behind covers: [CGRect]) -> Bool {
        var parts = [rect]
        for cover in covers {
            parts = parts.flatMap { part -> [CGRect] in
                let cut = part.intersection(cover)
                if cut.isNull || cut.isEmpty { return [part] }
                let strips = [
                    CGRect(x: part.minX, y: part.minY, width: part.width, height: cut.minY - part.minY),
                    CGRect(x: part.minX, y: cut.maxY, width: part.width, height: part.maxY - cut.maxY),
                    CGRect(x: part.minX, y: cut.minY, width: cut.minX - part.minX, height: cut.height),
                    CGRect(x: cut.maxX, y: cut.minY, width: part.maxX - cut.maxX, height: cut.height)
                ]
                return strips.filter { !$0.isEmpty }
            }
            if parts.isEmpty { return false }
        }
        return !parts.isEmpty
    }

    enum Destination: Equatable { case normal, hidden, rest(Int) }

    static func destination(
        front: pid_t?, activeGame: Bool, windows: [ActivityWindow],
        displays: [CGRect], fits: [Bool], preferred: Int?, playing: Set<pid_t> = [],
        avoidFullscreen: Bool = true, presentations: [CGWindowID: pid_t] = [:]
    ) -> Destination {
        guard !displays.isEmpty, fits.count == displays.count else { return .hidden }
        var covers = [CGRect](), blocked = Set<Int>(), occupied = Set<Int>()
        var locatedFront = false
        for w in windows where w.onScreen {
            let presenting = avoidFullscreen && (w.pid == front || presentations[w.id] == w.pid)
            for (i, display) in displays.enumerated() {
                let intersection = w.bounds.intersection(display)
                guard !intersection.isNull && !intersection.isEmpty else { continue }
                let foregroundGame = activeGame && w.pid == front && w.game
                if foregroundGame { locatedFront = true }
                let full = w.bounds.insetBy(dx: -2, dy: -2).contains(display)
                // Maximized windows with Dock auto-hide still leave the menu bar, so they
                // cover ~96–98% of screen.frame. Only treat true/near-true fullscreen as cover.
                // An occupied display is not a safe refuge for another game's
                // avoidance, even if its own foreground rule permits interaction.
                let nearFull = avoidFullscreen && !w.game && w.layer == 0
                    && coversNearlyFullScreen(intersection, display: display)
                let fullCover = full || nearFull
                if foregroundGame || (w.game && playing.contains(w.pid)) || (((avoidFullscreen && fullCover) || w.game) && exposed(intersection, behind: covers)) {
                    if w.game || presenting { blocked.insert(i) }
                    if fullCover { occupied.insert(i) }
                }
            }
            if w.opaque { covers.append(w.bounds) }
        }
        if activeGame && !locatedFront { return .hidden }
        if blocked.isEmpty { return .normal }
        let safe = displays.indices.filter { fits[$0] && !blocked.contains($0) && !occupied.contains($0) }
        if let preferred, safe.contains(preferred) { return .rest(preferred) }
        return safe.first.map(Destination.rest) ?? .hidden
    }
}

struct PlaySession {
    private var gameOwners = [CGWindowID: pid_t]()
    private var presentations = [CGWindowID: pid_t]()
    private var startingPID: pid_t?
    private var launchDeadline = 0.0

    func includeWindow(_ w: ActivityWindow, front: pid_t?, frontIsSystem: Bool, displays: [CGRect]) -> Bool {
        if w.layer == 0 || w.game { return true }
        guard presentations[w.id] == w.pid || (!frontIsSystem && w.pid == front) else { return false }
        return displays.contains { w.bounds.insetBy(dx: -2, dy: -2).contains($0) }
    }

    mutating func destination(
        front: pid_t?, activeGame: Bool, windows: [ActivityWindow],
        displays: [CGRect], fits: [Bool], preferred: Int?, now: Double,
        avoidFullscreen: Bool = true, quietPID: pid_t? = nil
    ) -> GameShield.Destination {
        let activePID = activeGame ? front : nil
        if startingPID != activePID {
            startingPID = activePID; launchDeadline = now + 2
        }
        let visible = windows.filter { $0.onScreen }
        var nextOwners = [CGWindowID: pid_t]()
        var nextPresentations = [CGWindowID: pid_t]()
        var playing = Set<pid_t>()
        for w in visible {
            let full = displays.contains { w.bounds.insetBy(dx: -2, dy: -2).contains($0) }
            // A video or slide deck can keep presenting on a second screen
            // while the user works elsewhere. Track the window, not its entire app.
            if avoidFullscreen && !w.game && w.pid != quietPID &&
                (w.pid == front || presentations[w.id] == w.pid) &&
                (full || (w.layer == 0 && displays.contains {
                    GameShield.coversNearlyFullScreen(w.bounds.intersection($0), display: $0)
                })) {
                nextPresentations[w.id] = w.pid
            }
            if w.game && (w.pid == front || gameOwners[w.id] == w.pid || full) {
                playing.insert(w.pid)
                nextOwners[w.id] = w.pid
            }
        }
        gameOwners = nextOwners
        presentations = nextPresentations
        let effectiveActive = activeGame && (now < launchDeadline || visible.contains { $0.pid == front && $0.game })
        return GameShield.destination(
            front: front, activeGame: effectiveActive, windows: visible,
            displays: displays, fits: fits, preferred: preferred, playing: playing,
            avoidFullscreen: avoidFullscreen, presentations: presentations
        )
    }
}
