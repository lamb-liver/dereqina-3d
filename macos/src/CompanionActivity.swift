import AppKit
import Foundation
import CoreGraphics

// Foreground rules, multi-monitor placement, and game refuge.
extension Companion3D {
    func updateAppObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for name in Self.appNotifications {
            center.removeObserver(self, name: name, object: nil)
            if !companionOnly {
                center.addObserver(self, selector: #selector(applicationsChanged(_:)), name: name, object: nil)
            }
        }
    }

    func toggleCompanionOnly() {
        companionOnly.toggle()
        DesktopFlag.companionOnly.save(companionOnly, to: PetRuntime.defaults)
        updateAppObservers()
        if companionOnly {
            // A running WindowServer call can finish. Discard it even after a quick off/on cycle.
            desktopMonitor.reset()
            applyForegroundRule(.automatic, name: nil)
            clearPreview()
            perch = PerchObservation()
            trackedWindow = .zero
            if seat != nil || hop != nil {
                dropToFloor(now: PetRuntime.uptime())
            } else if visit != nil {
                visit = nil
                cancelPendingTurn()
                beginStopWalk(now: PetRuntime.uptime())
            }
        }
        refreshActivity()
    }

    func setRule(_ identifier:String, _ rule:AppRule) {
        let id = identifier.lowercased()
        guard !id.isEmpty, id != Bundle.main.bundleIdentifier?.lowercased() else { return }
        appRules[id] = rule == .automatic ? nil : rule
        extraGames = Set(appRules.filter { $0.value == .rest }.keys)
        AppRule.save(appRules, to: PetRuntime.defaults, legacyGames: extraGames)
        refreshActivity()
    }

    @objc func selectGame() {
        guard !companionOnly else { return }
        let picker = NSOpenPanel()
        picker.title = "選擇應用程式"
        picker.directoryURL = URL(fileURLWithPath:"/Applications")
        picker.allowedContentTypes = [.application]
        guard picker.runModal() == .OK, let url = picker.url,
              let id = Bundle(url: url)?.bundleIdentifier?.lowercased() else { return }
        let alert = NSAlert()
        alert.messageText = "設定「\(url.deletingPathExtension().lastPathComponent)」"
        alert.informativeText = "安靜穿透和收起只在前景生效。避開所在螢幕會偵測可見視窗，沒有合適的位置時暫時收起。"
        let options = NSPopUpButton(frame:NSRect(x:0,y:0,width:265,height:26))
        options.addItems(withTitles: AppRule.allCases.map { $0.title })
        options.selectItem(at:AppRule.allCases.firstIndex(of:appRules[id] ?? .rest) ?? 0)
        alert.accessoryView = options
        alert.addButton(withTitle:"儲存")
        alert.addButton(withTitle:"取消")
        if alert.runModal() == .alertFirstButtonReturn {
            setRule(id,AppRule.allCases[options.indexOfSelectedItem])
        }
    }

    func applyForegroundRule(_ rule: AppRule, name: String?, identifier: String? = nil) {
        foregroundRuleID = rule == .automatic ? nil : identifier
        let entering = rule == .quiet
        foregroundRule = rule
        ruleName = name
        guard entering != ruleQuiet else { return }
        ruleQuiet = entering
        interaction.interrupt()
        let now = PetRuntime.uptime()
        if entering {
            queuedAction = nil
            view.emote = nil
            visit = nil
            if held != nil {
                let wasDragged = dragged
                held = nil; dragged = false; grabSpeech.end()
                if wasDragged { dropToFloor(now:now,cause:.release) }
            }
            if hop != nil { dropToFloor(now:now) }
            else if state == .walk || state == .startWalk { beginStopWalk(now: now) }
        } else if !quiet {
            nextLifeAt = now + 18
            nextVisitAt = now + 15
            if seat != nil { standAt = now + 30 }
        }
        refreshPointerControls()
    }

    func refreshPointerControls() {
        guard let panel else { return }
        if passThrough {
            cancelAllInteraction()
            setHoverBar(visible: false, animated: false)
        }
        updateHit(at: PetRuntime.cursor())
        closePanel?.ignoresMouseEvents = passThrough || !status.interactive || !panel.isVisible
        syncMenu()
    }

    @objc func applicationsChanged(_ note: Notification) {
        if companionOnly && Self.appNotifications.contains(note.name) { return }
        nextWindowCheck = 0
        if note.name == NSWorkspace.screensDidSleepNotification {
            if held != nil {
                held = nil
                grabSpeech.end()
                view.dragTiltDeg = 0
                if dragged { dragged = false; dropToFloor(now:PetRuntime.uptime()) }
            }
            screensAsleep = true
            // Withdraw every panel before wake can expose the previous desktop.
            if panel != nil {
                if shielded == false { revealAfterScan = true }
                applyProtection(true, now: PetRuntime.uptime())
            }
            scheduleTickTimer(); scheduleActivity()
            return
        }
        if note.name == NSWorkspace.didWakeNotification || note.name == NSWorkspace.screensDidWakeNotification {
            resetSeatObservation()
            // A system wake can precede display wake with the screens still dark.
            if note.name == NSWorkspace.screensDidWakeNotification { screensAsleep = false }
            previousTime = PetRuntime.uptime()
            desktopMonitor.clearOwners()
        } else if (note.name == NSWorkspace.didTerminateApplicationNotification || note.name == NSWorkspace.didLaunchApplicationNotification),
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            desktopMonitor.invalidate(app.processIdentifier)
        }
        if note.name == NSWorkspace.activeSpaceDidChangeNotification {
            cancelAllInteraction()
            prepareDesktopChange()
        }
        // Only the finished scan may bring the panels to the front.
        refreshActivity()
    }

    private func prepareDesktopChange() {
        guard shielded == false else { return }
        desktopChangePending = true
        closePanel.orderOut(nil)
        hideHoverChrome()
        // Keep AppKit's mouse capture when another display is connected.
        if !PetRuntime.screens().contains(where: { $0 == screen }) {
            held = nil
            dragged = false
            grabSpeech.end()
            view.dragTiltDeg = 0
            clearPreview()
        }
        if held == nil { panel.orderOut(nil) }
    }

    @objc func displayChanged() {
        checkSessionScreen()
        prepareDesktopChange()
        settingsWindow?.reloadDesktop()
        refreshActivity()
    }

    @objc func refreshActivity() { evaluateActivity(endingSnooze: false) }


    func evaluateActivity(endingSnooze cancel: Bool, windowList: CFArray? = nil, usedPrefetch: Bool = false) {
        let now = PetRuntime.uptime()
        // An asynchronous scan re-enters here. Update timers and menus once,
        // after the result, instead of rebuilding them on both passes.
        var waitingForScan = false
        defer {
            if !waitingForScan { scheduleTickTimer(); scheduleActivity(); syncMenu() }
        }
        guard !screensAsleep else { return }
        checkSessionScreen()
        expirePass(at: PetRuntime.now())
        if now >= nextBatteryCheck {
            nextBatteryCheck = now + 15
            onBatteryPower = isRunningOnBatteryPower()
        }
        defer {
            if !waitingForScan {
                checkReminders(now: now)
                if energy.linked { checkHoYoLABFull() }
            }
        }
        if let until = snoozeUntil {
            if !cancel && PetRuntime.now() < until {
                revealAfterScan = false
                applyProtection(true, now: now)
                return
            }
            snoozeUntil = nil
            revealAfterScan = true
        }
        // Keep sleep and manual hiding above this branch, and all desktop queries below it.
        if companionOnly {
            revealAfterScan = false
            applyProtection(false, now: now, immediate: true)
            keepPetFrontIfNeeded()
            return
        }
        let frontApp = PetRuntime.frontApp()
        if foregroundRule == .hide { revealAfterScan = true }
        let identifier = frontApp?.bundleIdentifier?.lowercased()
        let rule = identifier.flatMap { appRules[$0] } ?? .automatic
        applyForegroundRule(rule, name: rule == .automatic ? nil : frontApp?.localizedName, identifier: identifier)
        if rule == .hide {
            revealAfterScan = false
            applyProtection(true,now:now)
            return
        }
        if !usedPrefetch && PetRuntime.windows == nil && !testing {
            waitingForScan = true
            desktopMonitor.scan(front: frontApp?.processIdentifier, retry: { [weak self] in
                self?.refreshActivity()
            }) { [weak self] list in
                self?.evaluateActivity(endingSnooze: false, windowList: list, usedPrefetch: true)
            }
            return
        }
        let screens = PetRuntime.screens()
        let list = usedPrefetch ? windowList : PetRuntime.activityWindows()
        guard let list, let top = screens.first?.frame.maxY else { applyProtection(true, now: now); return }
        let displays = screens.map { CGRect(x: $0.frame.minX, y: top - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        let fits = screens.map { display in
            let size = display == screen ? panelSize : PetSizes.size(rememberedWidth(display))
            return allowed(display) && display.visibleFrame.width >= max(size.width,closePanel.frame.width)+24 &&
                display.visibleFrame.height >= size.height+closePanel.frame.height+24
        }
        let preferred = screens.firstIndex { $0 == screen }
        let route = desktopMonitor.destination(for: list, frontApp: frontApp, ruleQuiet: ruleQuiet,
            extraGames: extraGames, displays: displays, fits: fits, preferred: preferred,
            now: now, avoidFullscreen: avoidFullscreen)
        let reveal = revealAfterScan
        revealAfterScan = false
        switch route {
        case .normal: applyProtection(false, now: now, immediate: reveal)
        case .hidden: applyProtection(true, now: now)
        case .rest(let i): restOnDisplay(screens[i], now: now)
        }
        keepPetFrontIfNeeded()
    }

    func applyProtection(_ hide: Bool, now: Double, immediate: Bool = false) {
        defer { updateEnergySchedule() }
        if !hide && !immediate && (shielded == true || refuge != nil) {
            if clearSince == nil { clearSince = now }
            guard now - (clearSince ?? now) >= 2.0 else { return }
        }
        clearSince = nil
        if desktopChangePending {
            desktopChangePending = false
            if !hide && shielded == false && refuge == nil {
                reconcileDisplays()
                if !panel.isVisible { panel.orderFrontRegardless() }
                return
            }
        }
        guard shielded != hide || refuge != nil else { return }
        let wasResting = refuge != nil
        refuge = nil; shielded = hide
        if hide {
            if activeClipID == "seatpat" {
                enterState(.perched, clip:"perch", now:now)
                view.endBlend()
            }
            cancelAllInteraction()
            view.emote = nil
            clearPreview()
            cancelPendingTurn()
            panel.orderOut(nil); closePanel.orderOut(nil)
            hideHoverChrome()
            hintPanel?.orderOut(nil)
            pack.trimCache(); view.clearDetail()
            held = nil; dragged = false; grabSpeech.end()
            if hop != nil || wasResting { dropToFloor(now: now) }
            visit = nil; nextWindowCheck = 0
        } else {
            resetSeatObservation()
            if placement.beforeRefuge != nil { returnFromRefuge() }
            else if let cur = screen, !PetRuntime.screens().contains(cur) { restoreLastPlacement() }
            else if wasResting || (!freeRoamDesktop && seat == nil && position.y > (screen.map { floorOrigin(in:$0.visibleFrame) } ?? 4) + 0.5 && state != .falling) {
                dropToFloor(now: now)
            }
            nextWindowCheck = 0
            positionCloseButton()
            previousTime = now
            reconcileDisplays()
            panel.orderFrontRegardless()
            keepPetFrontIfNeeded()
        }
    }

}
