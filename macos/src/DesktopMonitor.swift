import AppKit

// The main thread owns scan state and game history. Only the window list is read off-thread.
final class DesktopMonitor {
    private var playSession = PlaySession()
    private var gameCache = GameCache<NSRunningApplication>()
    private var pendingScan: DispatchWorkItem?
    private var rescanNeeded = false
    private let windowScanQueue = DispatchQueue(label: "local.dereqina.pet3d.window-scan", qos: .utility)

    var isScanning: Bool { pendingScan != nil }

    func clearOwners() { gameCache = GameCache() }
    func invalidate(_ pid: pid_t) { gameCache.invalidate(pid) }

    func reset() {
        pendingScan?.cancel()
        pendingScan = nil
        rescanNeeded = false
        clearOwners()
        playSession = PlaySession()
    }

    func scan(front scannedPID: pid_t?, retry: @escaping () -> Void, complete: @escaping (CFArray?) -> Void) {
        if pendingScan != nil {
            rescanNeeded = true
            return
        }
        let scan = PetRuntime.activityWindows
        var list: CFArray?
        let job = DispatchWorkItem { list = scan() }
        pendingScan = job
        job.notify(queue: .main) { [weak self, weak job] in
            guard let self, let job, self.pendingScan === job else { return }
            self.pendingScan = nil
            // Never combine old windows with a new foreground app, Space or display layout.
            if self.rescanNeeded || scannedPID != PetRuntime.frontApp()?.processIdentifier {
                self.rescanNeeded = false
                retry()
                return
            }
            complete(list)
        }
        windowScanQueue.async(execute: job)
    }

    private func gamePID(_ pid: pid_t, window: CGWindowID?, extraGames: Set<String>) -> Bool {
        gameCache.lookup(
            pid, window: window, extra: extraGames,
            resolve: { NSRunningApplication(processIdentifier: pid) },
            alive: { !$0.isTerminated && $0.processIdentifier == pid },
            ready: { $0.isFinishedLaunching }
        ) { app in
            let id = app.bundleIdentifier?.lowercased() ?? ""
            let url = app.bundleURL
            let cat = url.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String }
            let auto = GameShield.isGame(id: id, name: app.localizedName ?? "", path: url?.path ?? app.executableURL?.path ?? "", category: cat ?? "", extra: [])
            return (id, auto)
        }
    }

    private func playCoverPID(_ pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        let path = app.bundleURL?.path ?? app.executableURL?.path ?? ""
        return GameShield.isPlayCoverApp(path: path)
    }

    func destination(for list: CFArray, frontApp: NSRunningApplication?, ruleQuiet: Bool,
                     extraGames: Set<String>, displays: [CGRect], fits: [Bool], preferred: Int?,
                     now: Double, avoidFullscreen: Bool) -> GameShield.Destination {
        // Only the explicitly quiet foreground app opts out of automatic
        // full-screen routing. Other games still block their own displays.
        let quietPID = ruleQuiet ? frontApp?.processIdentifier : nil
        let front = ruleQuiet ? nil : frontApp?.processIdentifier
        let frontIsSystem = frontApp?.bundleIdentifier.map { GameShield.systemOwners.contains($0.lowercased()) } ?? true
        let ownPID = getpid()
        var classified = [pid_t: Bool]()
        func isGame(_ pid: pid_t, window: CGWindowID?) -> Bool {
            if pid == quietPID { return false }
            if let c = classified[pid] { return c }
            let game = gamePID(pid, window: window, extraGames: extraGames)
            classified[pid] = game
            return game
        }
        var windows = [ActivityWindow]()
        for case let row as NSDictionary in list as NSArray {
            guard var w = WindowScan.activity(row, excluding: ownPID) else { continue }
            if isGame(w.pid, window: w.id) {
                w.game = true
            } else if w.pid != quietPID && displays.contains(where: { w.bounds.insetBy(dx: -2, dy: -2).contains($0) }) {
                // Only a fullscreen cover needs a PlayCover application lookup.
                w.game = playCoverPID(w.pid)
            }
            if playSession.includeWindow(w, front: frontApp?.processIdentifier, frontIsSystem: frontIsSystem, displays: displays) {
                windows.append(w)
            }
        }
        let activeGame: Bool
        if let front {
            if isGame(front, window: nil) { activeGame = true }
            else { activeGame = windows.contains { $0.pid == front && $0.game } }
        } else {
            activeGame = false
        }
        gameCache.retainOwners(classified)
        return playSession.destination(front: front, activeGame: activeGame, windows: windows,
            displays: displays, fits: fits, preferred: preferred, now: now,
            avoidFullscreen: avoidFullscreen, quietPID: quietPID)
    }
}
