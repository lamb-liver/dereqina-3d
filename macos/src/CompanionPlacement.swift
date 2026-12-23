import AppKit

// Bookmarks survive relaunch. The return point and geometry only apply to this session.
struct DesktopPlacement {
    fileprivate var positions = PositionMemory()
    fileprivate var previousArea: CGRect?
    fileprivate(set) var beforeRefuge: HomePosition?

    static func fraction(x: CGFloat, area: CGRect, width: CGFloat) -> CGFloat {
        min(1, max(0, (x - area.minX) / max(1, area.width - width)))
    }
}

extension Companion3D {
    func loadPlacement(_ defaults: UserDefaults) {
        placement.positions = PositionMemory.load(defaults)
    }

    func followDisplay(_ display: NSScreen) {
        screen = display
        placement.previousArea = display.visibleFrame
        positionCloseButton()
    }

    func allowed(_ display: NSScreen) -> Bool {
        guard let key = secondaryKey else { return true }
        return display != PetRuntime.screens().first && screenKey(display) == key
    }

    func checkSessionScreen() {
        if secondaryKey != nil && !PetRuntime.screens().dropFirst().contains(where: allowed) {
            quitApp()
            exit(0)
        }
    }

    func canSelectDisplay(_ display: NSScreen) -> Bool {
        status.interactive && shielded != true && allowed(display)
    }

    func selectDisplayKey(_ key: String) {
        guard let next = PetRuntime.screens().first(where: { canSelectDisplay($0) && screenKey($0) == key }) else { return }
        move(to: next, fraction: horizontalFraction())
        saveRecent()
    }

    func screenKey(_ display: NSScreen) -> String? {
        guard let num = display.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(num.uint32Value)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    func savedOrigin(_ display: NSScreen) -> CGPoint {
        let area = display.visibleFrame, sz = panelSize
        if let key = screenKey(display),
           let seats = PetRuntime.defaults.dictionary(forKey: "gameSeats"),
           let pair = seats[key] as? [Double], pair.count == 2,
           pair.allSatisfy({ $0.isFinite && (0...1).contains($0) }) {
            return CGPoint(
                x: area.minX + pair[0] * max(0, area.width - sz.width),
                y: area.minY + pair[1] * max(0, area.height - sz.height)
            )
        }
        return CGPoint(x: area.maxX - sz.width - 14, y: floorOrigin(in:area))
    }

    @objc func selectDisplay(_ item: NSMenuItem) {
        if let key = item.representedObject as? String { selectDisplayKey(key) }
    }

    func horizontalFraction() -> CGFloat {
        guard let area = placement.previousArea ?? screen?.visibleFrame else { return 0.5 }
        return DesktopPlacement.fraction(x: position.x, area: area, width: panel.frame.width)
    }

    func returnFromRefuge() {
        guard let saved = placement.beforeRefuge else { return }
        placement.beforeRefuge = nil
        if let display = displayFor(saved) { move(to:display,fraction:saved.fraction) }
        else { restoreLastPlacement() }
    }

    var fixedPosition: HomePosition? { placement.positions.fixed }

    private func location(at x: CGFloat? = nil) -> HomePosition? {
        guard status.interactive, let display = screen, let id = screenKey(display) else { return nil }
        let area = display.visibleFrame
        let fraction = DesktopPlacement.fraction(x: x ?? position.x, area: area, width: panel.frame.width)
        return HomePosition(key:id, fraction:fraction)
    }

    func saveRecent(at x: CGFloat? = nil) {
        guard refuge == nil, let point = location(at:x) else { return }
        originalScreenMissing = false
        placement.positions.recent = point
        placement.positions.save(PetRuntime.defaults)
    }

    @objc func rememberPosition() {
        guard let point = location() else { return }
        placement.positions.fixed = point
        originalScreenMissing = false
        placement.positions.recent = point
        placement.positions.save(PetRuntime.defaults)
    }

    @objc func forgetPosition() {
        guard status.interactive else { return }
        clearBookmark()
    }

    func clearBookmark() {
        placement.positions.fixed = nil
        placement.positions.save(PetRuntime.defaults)
    }

    func displayFor(_ point: HomePosition) -> NSScreen? {
        PetRuntime.screens().first { allowed($0) && screenKey($0) == point.key }
    }

    @objc func restoreHome() {
        guard status.interactive, let point = placement.positions.fixed, let target = displayFor(point) else { return }
        move(to:target,fraction:point.fraction)
        saveRecent()
    }

    // On reconnect, keep the current display. Only an explicit recall
    // moves the pet back to a bookmark on a reconnected display.
    func restoreLastPlacement() {
        guard status.interactive else { return }
        guard let point = placement.positions.preferred else {
            placeAtCursor()
            return
        }
        if let target = displayFor(point) {
            originalScreenMissing = false
            move(to:target,fraction:point.fraction)
        } else if let fallback = PetRuntime.screens().first(where: allowed) {
            // Losing a display isn't a user placement. Preserve both records.
            originalScreenMissing = true
            move(to:fallback,fraction:point.fraction)
            showHint(Product.missingScreenMessage(), glyph: .info, seconds: 5)
        }
    }

    func reconcileDisplays() {
        guard shielded == false, refuge == nil else { return }
        defer { placement.previousArea = screen?.visibleFrame }
        if originalScreenMissing, let saved = placement.positions.preferred, displayFor(saved) != nil {
            originalScreenMissing = false
        }
        guard let cur = screen, let id = screenKey(cur),
              let current = PetRuntime.screens().first(where:{ screenKey($0) == id }) else {
            restoreLastPlacement(); return
        }
        screen = current
        nextWindowCheck = 0
        let area = current.visibleFrame
        if seat != nil { _ = trackSeat(now:PetRuntime.uptime()) }
        else if held == nil && placement.previousArea != area {
            let old = placement.previousArea ?? area
            let ratio = DesktopPlacement.fraction(x: position.x, area: old, width: panel.frame.width)
            move(to:current,fraction:ratio)
        }
        positionCloseButton()
    }

    @objc func positionCloseButton() {
        guard let closePanel, let rect = refuge ?? screen?.visibleFrame ?? PetRuntime.screens().first?.visibleFrame else { return }
        let x = max(rect.minX,rect.maxX-closePanel.frame.width-14)
        let y = max(rect.minY,rect.maxY-closePanel.frame.height-12)
        let origin = avoidingTitlebar(CGPoint(x:x,y:y), size:closePanel.frame.size, in:rect)
        if origin != closePanel.frame.origin { closePanel.setFrameOrigin(origin) }
    }

    @objc func place() {
        guard status.interactive else { return }
        placeAtCursor()
        saveRecent()
    }

    private func placeAtCursor() {
        if secondaryKey != nil {
            if let d = PetRuntime.screens().dropFirst().first(where: allowed) { move(to:d,fraction:0.5) }
            return
        }
        let displays = PetRuntime.screens()
        if let display = displays.first(where: { $0.frame.contains(PetRuntime.cursor()) }) ?? displays.first {
            move(to:display,fraction:0.5)
        }
    }

    private func clearForRelocation() {
        clearPreview()
        clearTravel()
        queuedAction = nil
        held = nil
        dragged = false
        view.dragTiltDeg = 0
    }

    func move(to display:NSScreen, fraction:CGFloat) {
        guard refuge == nil, allowed(display) else { return }
        screen = display
        adoptWidth(rememberedWidth(display))
        placement.previousArea = display.visibleFrame
        let rect = display.visibleFrame
        clearForRelocation()
        if state != .idle { enterState(.idle, clip: "idle", now: PetRuntime.uptime()) }
        position = CGPoint(x:rect.minX + max(0,rect.width-panelSize.width)*fraction, y:floorOrigin(in:rect))
        panel.setFrame(NSRect(origin:position,size:panelSize),display:true)
        positionCloseButton()
        stateTimeLeft = PetRuntime.random(2.2...5.2)
        syncMenu()
    }

    func restOnDisplay(_ display: NSScreen, now: Double) {
        guard allowed(display) else { applyProtection(true,now:now); return }
        let area = display.visibleFrame
        clearSince = nil
        desktopChangePending = false
        if refuge == area && screen == display && shielded == false {
            if !panel.isVisible { panel.orderFrontRegardless() }
            return
        }
        if placement.beforeRefuge == nil {
            if let home = screen, let key = screenKey(home) {
                placement.beforeRefuge = HomePosition(key:key, fraction:horizontalFraction())
            } else {
                // The old display ID can disappear before its removal is delivered.
                placement.beforeRefuge = placement.positions.preferred
            }
        }
        closePanel.orderOut(nil)
        hideHoverChrome()
        panel.ignoresMouseEvents = true
        refuge = area; screen = display; shielded = false
        updateEnergySchedule()
        view.emote = nil
        clearForRelocation()
        adoptWidth(rememberedWidth(display))
        position = savedOrigin(display)
        panel.setFrame(NSRect(origin:position,size:panelSize),display:true)
        positionCloseButton()
        enterState(.perched, clip: "perch", now: now)
        panel.orderFrontRegardless()
    }
}
