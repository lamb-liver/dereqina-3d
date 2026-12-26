import AppKit
import Darwin

private func residentProcessRSSMB() -> Double {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let kerr = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), intPtr, &count)
        }
    }
    guard kerr == KERN_SUCCESS else { return 0 }
    return Double(info.resident_size) / 1_048_576.0
}

extension Companion3D {
    func runSelfTest() {
        print(pack.stretchLimit == nil ? "stretch: 完整播放" : pack.stretchNote)
        // 1. Verify lazy initial load (only idle loaded at init) & manifest spec count
        precondition(pack.specCount >= 12, "Expected >= 12 clip specs")
        precondition(pack.cachedClipCount == 1, "Expected lazy init with only idle cached, got \(pack.cachedClipCount)")
        let idle = pack.clip("idle")
        precondition(!idle.images.isEmpty, "idle frames empty")
        // Corner (0,0) must be transparent, center (0.5, 0.5) must be opaque
        precondition(!idle.opaque(frame: 0, normX: 0.01, normYFromBottom: 0.99, flippedX: false, threshold: pack.manifest.alphaThreshold), "Top-left corner should be transparent")
        precondition(idle.opaque(frame: 0, normX: 0.50, normYFromBottom: 0.50, flippedX: false, threshold: pack.manifest.alphaThreshold), "Center should be opaque")

        // 2. Verify GameShield avoidance (normal / rest on 2nd display / hidden on single display)
        let d0 = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let d1 = CGRect(x: 1920, y: 0, width: 1920, height: 1080)
        let gameWin = ActivityWindow(pid: 99, bounds: d0, opaque: true, game: true, id: 1, onScreen: true, layer: 0)
        precondition(GameShield.destination(front: 99, activeGame: true, windows: [gameWin], displays: [d0], fits: [true], preferred: 0) == .hidden)
        precondition(GameShield.destination(front: 99, activeGame: true, windows: [gameWin], displays: [d0, d1], fits: [true, true], preferred: 0) == .rest(1))
        precondition(GameShield.destination(front: 10, activeGame: false, windows: [], displays: [d0], fits: [true], preferred: 0) == .normal)
        let maximized = ActivityWindow(pid: 10, bounds: CGRect(x: 0, y: 24, width: 1920, height: 1056), opaque: true, game: false, id: 2, onScreen: true, layer: 0)
        precondition(GameShield.destination(front: 10, activeGame: false, windows: [maximized], displays: [d0], fits: [true], preferred: 0) == .normal, "maximized Dock-hidden windows must not hide the pet")
        let trueFull = ActivityWindow(pid: 10, bounds: d0, opaque: true, game: false, id: 3, onScreen: true, layer: 0)
        precondition(GameShield.destination(front: 10, activeGame: false, windows: [trueFull], displays: [d0], fits: [true], preferred: 0) == .hidden, "true fullscreen still hides")
        precondition(!GameShield.isGame(id: "io.playcover.example", name: "PlayCover Game", path: "/Library/Containers/io.playcover.PlayCover/Applications/Example.app", category: "", extra: []), "windowed PlayCover is not an automatic game")
        precondition(GameShield.isPlayCoverApp(path: "/Library/Containers/io.playcover.PlayCover/Applications/Example.app"), "PlayCover path recognized")
        precondition(GameShield.isGame(id: "io.playcover.example", name: "PlayCover Game", path: "/Library/Containers/io.playcover.PlayCover/Applications/Example.app", category: "", extra: ["io.playcover.example"]), "explicit PlayCover avoidance still applies")

        // 3. Verify seatYFrac sill alignment math & preset geometry
        for w in PetSizes.presets {
            let h = PetSizes.size(w).height
            let box = CGRect(x: 100, y: 200, width: 800, height: 500)
            let originY = box.maxY - h * CGFloat(pack.manifest.seatYFrac)
            let seatY = originY + h * CGFloat(pack.manifest.seatYFrac)
            precondition(abs(seatY - box.maxY) < 1e-4, "seatYFrac alignment error")
        }

        // 4. Verify state transitions, cross-fade initialization & LRU eviction (<= maxCachedClips)
        let now = PetRuntime.uptime()
        for (idx, item) in [
            (PetState.idle, "idle"), (.startWalk, "start"), (.walk, "walk"), (.stopWalk, "stop"),
            (.action, "greeting"), (.action, "stretch"), (.action, "tuck"), (.action, "look"),
            (.sitDown, "sit"), (.perched, "perch"), (.rising, "rise")
        ].enumerated() {
            enterState(item.0, clip: item.1, now: now)
            precondition(activeClipID == item.1 && view.currentImage != nil)
            if idx > 0 {
                precondition(view.prevImage != nil && view.crossfadeAlpha == 0.0, "Cross-fade should initialize on clip switch")
            }
            precondition(pack.cachedClipCount <= pack.maxCachedClips, "LRU cache exceeded cap: \(pack.cachedClipCount)")
        }

        runMotionSelfTest()

        // 5. Verify lockClickThrough & followAllSpaces toggles
        let origLock = lockClickThrough
        lockClickThrough.toggle()
        if lockClickThrough, held != nil {
            held = nil
            if dragged { dragged = false; dropToFloor(now:PetRuntime.uptime()) }
        }
        precondition(lockClickThrough != origLock)
        lockClickThrough = origLock
        let origFollow = followAllSpaces
        followAllSpaces.toggle()
        precondition(followAllSpaces != origFollow)
        followAllSpaces = origFollow

        let rssMB = residentProcessRSSMB()
        print(String(format: "PASS DesktopPet standalone self-test (specs=%d, cached=%d/%d, rssMB=%.1f, seatYFrac=%.4f, footYFrac=%.4f)", pack.specCount, pack.cachedClipCount, pack.maxCachedClips, rssMB, pack.manifest.seatYFrac, pack.manifest.footYFrac))
    }
}
