import AppKit
import Foundation
import ServiceManagement

// Menu actions, tick timers, login item, and width.
extension Companion3D {
    var walking: Bool { state.walking }

    @objc func doGreeting() { triggerAction("greeting") }
    @objc func doStretch() { triggerAction("stretch") }
    @objc func doTuck() { triggerAction("tuck") }
    @objc func standUp() { stayOnSill = false; if seat != nil { beginRise(then: nil) } }
    @objc func selectMode(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let choice = CompanionMode(rawValue: key) else { return }
        setMode(choice)
    }

    func setMode(_ choice: CompanionMode) {
        choice.save(PetRuntime.defaults)
        guard choice != mode else { return }
        mode = choice
        settingsWindow?.updateMode()
        let now = PetRuntime.uptime()
        interaction = CompanionInteraction()
        if mode != .free || ruleQuiet {
            cancelPendingTurn()
            visit = nil
            if hop != nil { dropToFloor(now: now) }
            else if state == .walk || state == .startWalk { beginStopWalk(now: now) }
        }
        if quiet { pack.trimCache(); view.emote = nil }
        else { nextLifeAt = now + PetRuntime.random(14...28) }
        if mode == .free {
            nextVisitAt = now + PetRuntime.random(12...24)
            stateTimeLeft = PetRuntime.random(2.2...5.2)
            if seat != nil { standAt = now + PetRuntime.random(24...45) }
        }
        if timer != nil { scheduleTickTimer() }
        syncMenu()
    }

    @objc func togglePin() {
        pinned.toggle()
        DesktopFlag.pinned.save(pinned, to: PetRuntime.defaults)
        applyPinnedLevels()
        keepPetFrontIfNeeded()
        syncMenu()
    }

    private var pinnedPetLevel: NSWindow.Level {
        pinned ? .statusBar : .normal
    }

    func applyPinnedLevels() {
        let petLevel = pinnedPetLevel
        panel?.level = petLevel
        closePanel?.level = pinned ? NSWindow.Level(rawValue: petLevel.rawValue + 1) : .normal
        hoverPanel?.level = pinned ? NSWindow.Level(rawValue: petLevel.rawValue + 2) : .normal
        hintPanel?.level = pinned ? NSWindow.Level(rawValue: petLevel.rawValue + 2) : .normal
    }

    func keepPetFrontIfNeeded() {
        guard pinned, !screensAsleep, shielded == false, refuge == nil || panel?.isVisible == true,
              status.interactive, panel?.isVisible == true else { return }
        panel.orderFrontRegardless()
        if closePanel?.isVisible == true { closePanel.orderFrontRegardless() }
        if hoverPanel?.isVisible == true { hoverPanel?.orderFrontRegardless() }
        if hintPanel?.isVisible == true { hintPanel?.orderFrontRegardless() }
    }

    @objc func toggleLife() { lifeEnabled.toggle(); DesktopFlag.lifeEnabled.save(lifeEnabled, to: PetRuntime.defaults); syncMenu() }
    @objc func toggleStrokes() { interaction.interrupt(); strokesEnabled.toggle(); DesktopFlag.strokesEnabled.save(strokesEnabled, to: PetRuntime.defaults); syncMenu() }
    @objc func toggleLockClickThrough() {
        if temporaryUntil != nil { endTemporaryPass(); return }
        view.emote = nil
        cancelTap()
        interaction.interrupt()
        lockClickThrough.toggle()
        DesktopFlag.lockClickThrough.save(lockClickThrough, to: PetRuntime.defaults)
        refreshPointerControls()
        announcePassThroughChange()
    }

    @objc func toggleFollowAllSpaces() {
        followAllSpaces.toggle()
        DesktopFlag.followAllSpaces.save(followAllSpaces, to: PetRuntime.defaults)
        applyCollectionBehavior()
        syncMenu()
    }

    var launchAtLoginEnabled: Bool { loginKind == .enabled }

    var loginItemStatusText: String {
        let status = Product.loginStatusLabel(loginKind)
        return loginItemError.isEmpty ? status : status + " · " + loginItemError
    }

    func refreshLoginItemStatus(_ status: SMAppService.Status = SMAppService.mainApp.status,
                                changeError: String? = nil) {
        let previous = loginKind
        switch status {
        case .enabled: loginKind = .enabled
        case .notRegistered: loginKind = .disabled
        case .requiresApproval: loginKind = .requiresApproval
        case .notFound: loginKind = .failed
        @unknown default: loginKind = .failed
        }
        // A failed change can leave the service enabled. Keep its error until
        // a successful retry or an external change in System Settings.
        if let changeError { loginItemError = changeError }
        else if previous != loginKind { loginItemError = "" }
        if loginKind == .failed && loginItemError.isEmpty {
            loginItemError = status == .notFound ? "macOS 找不到此 App 的登入項目，請在系統設定中確認。" :
                "無法讀取登入項目狀態，請打開系統設定確認。"
        }
        settingsWindow?.updateLoginStatus()
    }

    @objc func openLoginItemSettings() {
        if #available(macOS 13.0, *) {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc func toggleLaunchAtLogin() {
        if #available(macOS 13.0, *) {
            do {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                } else {
                    try SMAppService.mainApp.register()
                }
                refreshLoginItemStatus(changeError: "")
            } catch {
                // Preserve the actual service state, including a failed attempt to disable it.
                refreshLoginItemStatus(changeError: error.localizedDescription)
                showHint("無法變更登入項目，請到「設定 → 一般」查看。", glyph: .warning, seconds: 5)
            }
        }
        syncMenu()
    }

    func applyCollectionBehavior() {
        let behavior: NSWindow.CollectionBehavior = followAllSpaces
            ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            : [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel?.collectionBehavior = behavior
        closePanel?.collectionBehavior = behavior
        hoverPanel?.collectionBehavior = behavior
        hintPanel?.collectionBehavior = behavior
    }

    func scheduleActivity() {
        activityTimer?.invalidate()
        activityTimer = nil
        guard !screensAsleep else { return }
        guard let next = CompanionSchedule.activityDelay(
            now: PetRuntime.now(), snooze: snoozeUntil, reminder: activeReminder?.fireAt,
            temporaryPass: temporaryUntil
        ) else { return }
        let poll = Timer(timeInterval:next, target:self, selector:#selector(refreshActivity),userInfo:nil,repeats:false)
        poll.fireDate = Date(timeIntervalSinceNow:next)
        poll.tolerance = min(0.08, next * 0.05)
        RunLoop.main.add(poll,forMode:.common)
        activityTimer = poll
    }

    func scheduleTickTimer() {
        guard !screensAsleep, shielded == false else {
            timer?.invalidate()
            timer = nil
            return
        }
        let resting = held == nil && view.prevImage == nil && abs(view.dragTiltDeg) <= 0.05 &&
            abs(view.squashY - 1) <= 0.01 && ((state == .idle && seat == nil) || refuge != nil)
        let restLimit: Double = quiet || refuge != nil ? 10 : 15
        let hz = CompanionSchedule.frameRate(
            state: state, lowPower: effectiveLowPower, held: held != nil,
            interactive: view.emote != nil || (cursorNearby && !passThrough && status.interactive),
            drop: drop, time: clipTime, actionFPS: view.prevImage == nil ? (view.sample?.clip.spec.fps ?? 15) : nil,
            restFPS: resting ? min(restLimit, max(8, pack.manifest.fps)) : nil
        )
        let interval = 1.0/hz
        if let timer, timer.isValid && timer.timeInterval == interval { return }
        timer?.invalidate()
        let t = Timer(timeInterval:interval, target:self, selector:#selector(tick), userInfo:nil, repeats:true)
        if hz == 15, timer?.timeInterval == CompanionSchedule.frameInterval,
           pack.builtInPoses, state == .idle || state == .action {
            t.fireDate = Date(timeIntervalSinceNow: CompanionSchedule.firstRestDelay(time: clipTime))
        }
        t.tolerance = resting ? interval * 0.05 : 0
        RunLoop.main.add(t, forMode:.common)
        timer = t
    }

    @objc func powerStateChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if #available(macOS 12.0, *) {
                self.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
            self.onBatteryPower = isRunningOnBatteryPower()
            self.scheduleTickTimer()
            self.syncMenu()
        }
    }

    @objc func hideFor(_ sender: NSMenuItem) {
        snoozeUntil = PetRuntime.now().addingTimeInterval(Double(sender.tag) * 60)
        refreshActivity()
    }

    @objc func toggleSnooze() {
        guard snoozeUntil != nil else { return }
        evaluateActivity(endingSnooze: true)
    }

    @objc func toggleHideShow() {
        if snoozeUntil != nil { toggleSnooze() }
        else {
            snoozeUntil = Date.distantFuture
            refreshActivity()
        }
    }

    @objc func toggleStayOnSill() {
        guard seat != nil && state != .rising else { return }
        stayOnSill.toggle()
        if !stayOnSill { standAt = max(standAt, PetRuntime.uptime() + 6) }
        syncMenu()
    }

    @objc func openSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindowController(companion: self) }
        settingsWindow?.show()
    }

    func showSettings(tab: String, ruleID: String? = nil) {
        if settingsWindow == nil { settingsWindow = SettingsWindowController(companion: self) }
        settingsWindow?.show(tab: tab, ruleID: ruleID)
    }

    @objc func editCurrentRule(_ sender: NSMenuItem) {
        // Opening Settings can itself change the foreground app.
        showSettings(tab: "桌面", ruleID: sender.representedObject as? String)
    }

    func editAppRule(_ id: String) {
        let alert = NSAlert()
        alert.messageText = "編輯 App 規則"
        let options = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 265, height: 26))
        options.addItems(withTitles: AppRule.allCases.map { $0.title })
        options.selectItem(at: AppRule.allCases.firstIndex(of: appRules[id] ?? .automatic) ?? 0)
        alert.accessoryView = options
        alert.addButton(withTitle: "儲存")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            setRule(id, AppRule.allCases[options.indexOfSelectedItem])
        }
    }

    func maybeShowIntroHint() {
        guard !introSeen, hintPanel != nil, hintView != nil, !desktopChangePending,
              hintHideAt <= PetRuntime.uptime() || hintView?.text == Product.introHintText(menuBar: true) else { return }
        var gate = Product.IntroGate()
        gate.seen = introSeen
        gate.characterVisible = panel?.isVisible == true && status.interactive
        gate.hiddenByAvoidance = shielded == true || refuge != nil
        gate.hiddenByRule = foregroundRule == .hide
        gate.asleep = screensAsleep
        guard Product.canConsumeIntro(gate) else { return }
        showHint(Product.introHintText(menuBar: true), glyph: .info, seconds: 6)
        introSeen = true
        introReplayPending = false
        settingsWindow?.updateReplayStatus()
        PetRuntime.defaults.set(true, forKey: "pet.seenIntroHint")
    }

    @objc func replayIntroHint() {
        introSeen = false
        introReplayPending = true
        PetRuntime.defaults.set(false, forKey: "pet.seenIntroHint")
        maybeShowIntroHint()
        settingsWindow?.updateReplayStatus()
    }

    @objc func confirmResetSettings() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "重設為預設值？"
        alert.informativeText = Product.resetConfirmationText()
        alert.addButton(withTitle: "重設")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        resetDesktopSettings()
    }

    func resetDesktopSettings() {
        setMode(.free)
        if !pinned { togglePin() }
        if lockClickThrough { toggleLockClickThrough() }
        if !followAllSpaces { toggleFollowAllSpaces() }
        approachCursor = true
        seekSill = true
        persistExploreFlags()
        if !lifeEnabled { toggleLife() }
        if !strokesEnabled { toggleStrokes() }
        if !responsive { toggleResponses() }
        if !hoverChromeEnabled { toggleHoverChrome() }
        reduceMotionPreference = false
        DesktopFlag.reduceMotion.save(false, to: PetRuntime.defaults)
        motionPreferenceChanged()
        requestWidth(144)
        clearBookmark()
        appRules.removeAll()
        extraGames.removeAll()
        AppRule.save(appRules, to: PetRuntime.defaults)
        clearHotkeys()
        cancelReminder()
        stayOnSill = false
        syncMenu()
    }

    func announceOnce(_ text: String) {
        guard text != lastAnnounced else { return }
        lastAnnounced = text
        if let button = statusItem?.button {
            NSAccessibility.post(element: button, notification: .announcementRequested, userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ])
        }
    }

    var sizeBusy:Bool {
        inDescent || hop != nil || held != nil || state.walking
    }

    func saveSizes() {
        sizeSaveTimer?.invalidate()
        sizeSaveTimer = nil
        sizing.save(PetRuntime.defaults)
    }

    private func scheduleSizeSave() {
        sizeSaveTimer?.invalidate()
        let timer = Timer(timeInterval:0.20,repeats:false) { [weak self] _ in self?.saveSizes() }
        sizeSaveTimer = timer
        RunLoop.main.add(timer,forMode:.common)
    }

    func applicationWillTerminate(_ notification: Notification) {
        unregisterGlobalHotkeys()
        timer?.invalidate(); timer = nil
        activityTimer?.invalidate(); activityTimer = nil
        singleTap?.invalidate(); singleTap = nil
        stopEnergyTimer()
        hideHoverChrome()
        panel?.orderOut(nil)
        closePanel?.orderOut(nil)
        hoverPanel?.orderOut(nil)
        hintPanel?.orderOut(nil)
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        DistributedNotificationCenter.default().removeObserver(self)
        if sizeSaveTimer != nil { saveSizes() }
    }

    @objc func stepWidth(_ sender:NSMenuItem) {
        guard sender.tag == -1 || sender.tag == 1 else { return }
        requestWidth(selectedWidth + sender.tag)
    }

    @objc func changeSize(_ sender:NSMenuItem) {
        guard PetSizes.presets.indices.contains(sender.tag) else { return }
        requestWidth(PetSizes.presets[sender.tag])
    }

    func requestWidth(_ width:Int) {
        guard canAdjustWidth, let display = screen else { return }
        let id = screenKey(display)
        let pt = min(216,max(108,width))
        sizing.set(pt,for:id)
        scheduleSizeSave()
        if sizeBusy {
            deferredSize = pt == widthPt ? nil : pt
            settingsWindow?.updatePlacement()
            return
        }
        updateWidth(pt,in:display)
    }

    func alignedOrigin(_ point:CGPoint,on display:NSScreen) -> CGPoint {
        let scale = max(1,display.backingScaleFactor)
        return CGPoint(x:(point.x*scale).rounded()/scale,y:(point.y*scale).rounded()/scale)
    }

    private func updateWidth(_ pt:Int,in display:NSScreen) {
        interaction.interrupt()
        deferredSize = nil
        guard widthPt != pt else { settingsWindow?.updatePlacement(); return }
        let area = display.visibleFrame
        let size = PetSizes.size(pt)
        let oldCenter = position.x + panel.frame.width/2
        let anchor = sitPoint
        widthPt = pt
        let seated = seat != nil
        let x = seated ? anchor.x - size.width*CGFloat(pack.manifest.sitXFrac) : oldCenter-size.width/2
        let y = seated ? anchor.y - size.height*CGFloat(pack.manifest.seatYFrac) : (freeRoamDesktop ? position.y : floorOrigin(in:area))
        position = CGPoint(x:max(area.minX,min(area.maxX-size.width,x)),
                           y:max(area.minY,min(area.maxY-size.height,y)))
        panel.setFrame(NSRect(origin:alignedOrigin(position,on:display),size:size),display:true)
        if pt <= 144 { view.clearDetail() }
        if seated {
            // Keep the same seat if it still fits. A blocked ledge uses
            // the usual invalidation grace period and safe landing path.
            nextWindowCheck = 0
            _ = trackSeat(now:PetRuntime.uptime())
        }
        syncMenu()
    }

    func flushSize() {
        guard let pt=deferredSize, !sizeBusy, let display=screen, status.interactive,
              shielded == false, refuge == nil else { return }
        updateWidth(pt,in:display)
    }

    func rememberedWidth(_ display:NSScreen) -> Int {
        sizing.width(screenKey(display))
    }

    func adoptWidth(_ pt:Int) {
        deferredSize = nil
        guard widthPt != pt else { return }
        widthPt = pt
        if pt <= 144 { view.clearDetail() }
    }

    func floorOrigin(in area:CGRect) -> CGFloat {
        // All sizes share the visible sole line of the 144 pt pose.
        let canonicalH = PetSizes.size(max(1, pack.manifest.canonicalPt)).height
        let inset = 4 + (canonicalH-panelSize.height)*CGFloat(pack.manifest.footYFrac)
        return area.minY + max(0,inset.rounded())
    }

    @objc func quitApp() {
        timer?.invalidate(); timer = nil
        activityTimer?.invalidate(); activityTimer = nil
        panel?.orderOut(nil)
        closePanel?.orderOut(nil)
        hideHoverChrome()
        NSApp.terminate(nil)
    }

}
