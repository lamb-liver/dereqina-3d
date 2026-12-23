import AppKit
import Foundation
import CoreGraphics
import QuartzCore
import ServiceManagement
import Darwin
import IOKit.ps

func isRunningOnBatteryPower() -> Bool {
    guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let rawType = IOPSGetProvidingPowerSourceType(snapshot)?.takeRetainedValue() else {
        return false
    }
    return (rawType as String) == kIOPSBatteryPowerValue
}

final class Companion3D: NSObject, NSApplicationDelegate {
    let testing = CommandLine.arguments.contains("--self-test")
    var pack: PetPack!
    var panel: NSPanel!
    var closePanel: NSPanel!
    let view = Pet3DView(frame: .zero)
    var statusItem: NSStatusItem!

    private var sizing = PetSizes()
    private(set) var widthPt = 144
    private var sizeSaveTimer:Timer?
    var pinned = true
    var settingsWindow: SettingsWindowController?
    var stayOnSill = false
    var originalScreenMissing = false
    var loginItemError = ""
    var loginKind: Product.LoginKind = .disabled
    var lastAnnounced = ""
    private(set) var mode: CompanionMode = .free
    private(set) var ruleQuiet = false
    private(set) var foregroundRule = AppRule.automatic
    private var ruleName: String?
    private(set) var foregroundRuleID: String?
    var quiet: Bool { mode == .quiet || ruleQuiet }
    private(set) var temporaryUntil: Date?
    var passSources: Product.PassSources {
        .init(preferenceManual: lockClickThrough, timed: temporaryUntil != nil, rule: ruleQuiet)
    }
    var passThrough: Bool { Product.effectivePass(passSources) }
    var curiosity=Curiosity()
    private var motionResponse=FollowThrough()
    private var approaching: CGPoint?
    var perch = PerchObservation()
    private var exploring:Bool { canAutonomous && mode == .free }
    var exploreEnabled = true
    var approachCursor = true
    var seekSill = true
    var reduceMotionPreference: Bool?
    var reduceMotionEnabled: Bool {
        Polish.reduceMotionActive(userPreference: reduceMotionPreference ?? false,
                                  systemPreference: PetRuntime.systemReduceMotion())
    }
    @objc func toggleApproachCursor() {
        approachCursor.toggle()
        persistExploreFlags()
        if !approachCursor && approaching != nil {
            approaching = nil
            cancelPendingTurn()
            beginStopWalk(now: PetRuntime.uptime())
        }
    }
    @objc func toggleSeekSill() {
        seekSill.toggle()
        if !seekSill && visit != nil {
            visit = nil
            cancelPendingTurn()
            if hop != nil { dropToFloor(now: PetRuntime.uptime()) }
            else { beginStopWalk(now: PetRuntime.uptime()) }
        }
        persistExploreFlags()
    }
    func persistExploreFlags() {
        exploreEnabled = approachCursor || seekSill
        curiosity.reset()
        DesktopFlag.explore.save(exploreEnabled, to: PetRuntime.defaults)
        DesktopFlag.approachCursor.save(approachCursor, to: PetRuntime.defaults)
        DesktopFlag.seekSill.save(seekSill, to: PetRuntime.defaults)
        syncMenu()
    }
    @objc func toggleReduceMotion() {
        reduceMotionPreference = !(reduceMotionPreference ?? false)
        DesktopFlag.reduceMotion.save(reduceMotionPreference ?? false, to: PetRuntime.defaults)
        motionPreferenceChanged()
    }

    private var appliedReduceMotion = false
    func observeMotionChanges(in center: NotificationCenter) {
        appliedReduceMotion = reduceMotionEnabled
        center.addObserver(self, selector: #selector(motionPreferenceChanged),
                           name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    @objc private func motionPreferenceChanged() {
        settingsWindow?.updateMotionNotice()
        let reduced = reduceMotionEnabled
        guard appliedReduceMotion != reduced else { return }
        appliedReduceMotion = reduced
        let now = PetRuntime.uptime()
        if reduced {
            cancelPendingTurn()
            approaching = nil
            visit = nil
            sway = DragSway()
            view.dragTiltDeg = 0
            if hop != nil { dropToFloor(now: now) }
            else { beginStopWalk(now: now) }
        } else {
            // Do not immediately replay automatic activity that expired during the pause.
            nextLifeAt = max(nextLifeAt, now + 8)
            nextVisitAt = max(nextVisitAt, now + 3)
            if seat != nil { standAt = max(standAt, now + 6) }
        }
        syncMenu()
    }
    var passHotkey = HotkeyChord()
    var hideHotkey = HotkeyChord()
    var hotkeyNotice = ""
    var globalHotkeysEnabled: Bool { (passHotkey.assigned && passHotkey.registered) || (hideHotkey.assigned && hideHotkey.registered) }
    var avoidFullscreen = DesktopFlag.avoidFullscreen.read(PetRuntime.defaults)
    var batterySaverEnabled = DesktopFlag.batterySaver.read(PetRuntime.defaults)
    var onBatteryPower = false
    private var nextBatteryCheck: Double = 0
    private var batterySaverActive: Bool { batterySaverEnabled && onBatteryPower }
    var effectiveLowPower: Bool { lowPowerMode || batterySaverActive }

    let hotkeys = HotkeyRegistration()

    var activeReminder: LocalReminder? {
        didSet { if activeReminder != oldValue { refreshingReminder = nil } }
    }
    private var refreshingReminder: LocalReminder?
    private var reminderBanner: (text: String, until: Double)?

    @objc func toggleAvoidFullscreen() {
        avoidFullscreen.toggle()
        DesktopFlag.avoidFullscreen.save(avoidFullscreen, to: PetRuntime.defaults)
        refreshActivity()
    }

    @objc func toggleBatterySaver() {
        batterySaverEnabled.toggle()
        DesktopFlag.batterySaver.save(batterySaverEnabled, to: PetRuntime.defaults)
        onBatteryPower = isRunningOnBatteryPower()
        scheduleTickTimer()
        syncMenu()
    }

    // MARK: - Gentle Local-Only Reminders

    private func confirmReplaceReminder(with proposed: LocalReminder) -> Bool {
        guard let active = activeReminder else { return true }
        let alert = NSAlert()
        alert.messageText = "已有提醒"
        alert.informativeText = Polish.reminderReplacePrompt(kind: active.kind.rawValue, clock: active.targetClock,
            newKind: proposed.kind.rawValue, newClock: proposed.targetClock)
        alert.addButton(withTitle: "取代")
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func scheduleReminder(_ r: LocalReminder) {
        guard confirmReplaceReminder(with: r) else { return }
        activeReminder = r
        reminderBanner = nil
        r.save(PetRuntime.defaults)
        if snoozeUntil != nil { scheduleActivity() }
        respond(r.kind.glyph, r.kind.color)
        syncMenu()
        settingsWindow?.reloadReminders()
    }

    @objc func remindRest25() { scheduleReminder(LocalReminder(kind: .rest, fireAt: Date(timeIntervalSinceNow: 25 * 60))) }
    @objc func remindWater45() { scheduleReminder(LocalReminder(kind: .water, fireAt: Date(timeIntervalSinceNow: 45 * 60))) }

    @objc func promptZZZBatteryReminder() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "絕區零電量回滿提醒"
        alert.informativeText = "輸入目前電量。上限 240、每 6 分鐘 +1。"
        let input = ManualEnergyInput()
        alert.accessoryView = input
        alert.addButton(withTitle: "開始倒數")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = input.field
        while alert.runModal() == .alertFirstButtonReturn {
            if let reminder = input.reminder {
                scheduleReminder(reminder)
                return
            }
            input.validate()
        }
    }

    @objc func cancelReminder() {
        activeReminder = nil
        reminderBanner = nil
        LocalReminder.clear(PetRuntime.defaults)
        if snoozeUntil != nil { scheduleActivity() }
        syncMenu()
        settingsWindow?.reloadReminders()
    }

    private func deliverReminder(_ reminder: LocalReminder, now: Double, text: String) {
        reminderBanner = (text, now + 60)
        if emotesEnabled {
            view.emote = EmoteParticle(
                text: reminder.kind.glyph,
                color: reminder.kind.color,
                duration: 3.2,
                startXFrac: 0.70,
                startYFrac: 0.70,
                driftX: 4
            )
        }
        if state == .idle && seat == nil && !quiet && !passThrough && status.interactive && !reduceMotionEnabled {
            let clip = reminder.kind == .zzzBattery ? "greeting" : "look"
            facingLeft = false
            enterState(.action, clip: clip, now: now, autonomous:true)
        }
        syncMenu()
    }

    // Only the completed display scan can release a held reminder. Never consume
    // one while the previous foreground app is still being replaced.
    private var canPresentReminder: Bool {
        activityScan == .idle && !screensAsleep && shielded == false && refuge == nil &&
            status.interactive && panel?.isVisible == true
    }

    func checkReminders(now: Double, at date: Date = Date()) {
        if let banner = reminderBanner, now >= banner.until {
            reminderBanner = nil
            settingsWindow?.reloadReminders()
        }
        guard let active = activeReminder, date >= active.fireAt else { return }
        let policy = Polish.missedReminderPolicy(kind: active.kind.rawValue,
            overdueSeconds: date.timeIntervalSince(active.fireAt), blocked: !canPresentReminder, alreadyDelivered: false)
        guard policy != .hold else { return }

        var text = active.kind.banner
        if policy == .refreshEnergyFirst && hoyolabLinked && energy.backgroundAllowed {
            if refreshingReminder != active {
                refreshingReminder = active
                energy.refresh(force: true)
            }
            guard !energy.fetching else { return }
            if energy.confirmedFull {
                text = "絕區零電量已回滿"
            } else if energy.error == nil, energy.pause == nil, let snapshot = energy.snapshot {
                text = "手動估算到期 · 同步電量 \(snapshot.current)/\(snapshot.max)"
            }
        }
        activeReminder = nil
        LocalReminder.clear(PetRuntime.defaults)
        defer { settingsWindow?.reloadReminders() }
        guard policy != .skipStale else { return }
        if active.kind == .zzzBattery && hoyolabLinked && energy.confirmedFull && checkHoYoLABFull() {
            // The automatic notification already played the greeting.
            reminderBanner = (text, now + 60)
            return
        }
        deliverReminder(active, now: now, text: text)
    }

    func reminderInspectLine() -> String? {
        if let active = activeReminder {
            if refreshingReminder == active && energy.fetching { return "手動估算到期 · 正在同步電量…" }
            if Date() >= active.fireAt { return active.kind.title + "提醒已到" }
            return active.kind.title + " · " + active.targetClock + " · " + formatRemaining(active.fireAt)
        }
        if let banner = reminderBanner { return banner.text }
        return nil
    }

    private func formatRemaining(_ target: Date) -> String {
        let secs = max(0, Int(ceil(target.timeIntervalSinceNow)))
        let totalMins = max(1, (secs + 59) / 60)
        let h = totalMins / 60, m = totalMins % 60
        return h > 0 ? "剩 \(h) 時 \(m) 分" : "剩 \(m) 分"
    }

    var freeRoamDesktop = DesktopFlag.freeRoamDesktop.read(PetRuntime.defaults)
    @objc func toggleFreeRoamDesktop() {
        freeRoamDesktop.toggle()
        DesktopFlag.freeRoamDesktop.save(freeRoamDesktop, to: PetRuntime.defaults)
        if !freeRoamDesktop, seat == nil, refuge == nil, let area = screen?.visibleFrame,
           position.y > floorOrigin(in: area) + 3 {
            dropToFloor(now: PetRuntime.uptime(), cause: .interrupted)
        }
        syncMenu()
    }
    @objc func kickFeet() {
        guard state == .perched,seat != nil,canRespond,pack.hasPoses else {return}
        seatedReply(.leftShoe)
    }
    private var patAt: Double?
    private func seatedReply(_ zone:PetTouch) {
        let id=(zone == .leftShoe || zone == .rightShoe) ? "swing":"seatpat"
        guard activeClipID != id else { return }
        if id == "seatpat", activeClipID == "perch", pack.builtInPoses, !reduceMotionEnabled {
            let frames = CompanionTransitions.framesUntilPat(from: frameIndex)
            if frames > 0 {
                patAt = patAt ?? (clipTime + Double(frames) / 15)
                return
            }
        }
        enterState(.perched,clip:id,now:PetRuntime.uptime())
    }
    var social = SocialState(defaults: PetRuntime.defaults)
    var responsive = true
    private var liftTime = 0.0
    private var gazeReference:CGPoint?
    var canRespond: Bool { responsive && Polish.quietAllowsUserClick(quiet: quiet, interactive: status.interactive, passThrough: passThrough) }
    var lifeSources: Product.LifeSources {
        .init(preference: lifeEnabled, batteryPause: batterySaverActive,
              quietPause: mode == .quiet, systemLowPower: lowPowerMode, reducedMotion: reduceMotionEnabled,
              interactive: status.interactive, responses: responsive, pass: passSources)
    }
    private var canAutonomous: Bool { Product.effectiveLife(lifeSources) }
    @objc func toggleResponses() {
        responsive.toggle()
        social.rest()
        DesktopFlag.responses.save(responsive, to: PetRuntime.defaults)
        syncMenu()
    }
    @objc func resetBond() {
        PetRuntime.defaults.removeObject(forKey:SocialState.key)
        social = SocialState(defaults: PetRuntime.defaults)
    }
    @objc func smile() { if pack.hasPoses { triggerAction("nuzzle") } }
    @objc func doze() { triggerAction("drowsy") }

    var emotesEnabled = true
    private var cursorNearby = false
    var showCloseButton = false
    var pressure: DispatchSourceMemoryPressure?
    var lifeEnabled = true
    var strokesEnabled = true
    var lockClickThrough = false
    var followAllSpaces = true
    var lowPowerMode = false
    var menuOpen = false {
        didSet {
            if menuOpen { cancelTap(); interaction.interrupt() }
            else {
                if sizeSaveTimer != nil { saveSizes() }
                previousTime = PetRuntime.uptime()
            }
        }
    }
    private var singleTap: Timer?
    private var pendingTap: PetTouch?
    private var candidate: ClickCandidate?
    private var deferredSize: Int?
    var crossfadeElapsed: Double = 1.0
    var crossfadeDuration: Double = 0.13
    var phaseOffset = 0

    // Motion & State Machine
    var state: PetState = .idle
    var activeClipID = "idle"
    private var autonomousAction = false
    var clipTime: Double = 0
    var frameIndex = 0
    var facingLeft = false
    var queuedAction: String?

    var screen: NSScreen?
    var position = CGPoint.zero
    var velocity = CGVector.zero
    var stateTimeLeft: Double = 3.0
    var nextLifeAt: Double = 0
    var nextVisitAt: Double = 0

    // Drag & Gravity
    private(set) var drop: DropPlan?
    var inDescent: Bool { state.inDescent }
    private var dragMotion = DragMotion()
    var held: CGPoint? {
        didSet { if held == nil { clearPreview() } }
    }
    var grabStart = CGPoint.zero
    var lastCursorSpeed = 0.0
    private var lastPointer = CGPoint.zero
    var dragged = false

    private var interaction = CompanionInteraction()

    // Window-Ledge Perch Tracking
    var seat: (id: CGWindowID, fraction: CGFloat)? {
        didSet {
            if oldValue?.id != seat?.id { stayOnSill = false }
            if seat == nil { view.insideShelf = false }
            if oldValue?.id != seat?.id && closePanel?.isVisible == true { positionCloseButton() }
        }
    }
    var trackedWindow = CGRect.zero {
        didSet {
            if oldValue != trackedWindow && closePanel?.isVisible == true { positionCloseButton() }
        }
    }
    var mouseWasDown = false
    var stableSince: Double = 0
    var nextWindowCheck: Double = 0
    var nextSeatProbe: Double = 0
    var standAt: Double = 0
    var visit: (id: CGWindowID, point: CGPoint)?
    var hop: SillHop?
    private var checkedLaunch = false
    private var checkedCrest = false
    private var walkGoal: CGFloat?
    var walkSpeed: Double = 0
    private var turnWait = 0.0
    private var deferredWalk: CGFloat?
    private var pendingWalkLeft = false
    private var midWalkPaused = false
    private var squash = LandingSquash()
    private var sway = DragSway()
    private var turnGate = TurnGate()
    private var gazeGate = GazeHysteresis()
    private var life = BehaviorScheduler()
    private var inactivity = InactivityWatch()
    private var glance = GlanceWatch()
    private var lastUserCursor: CGPoint?
    private var releaseBridge: String?
    private var walkCycles = 0
    private var walkElapsed = 0.0
    private var walkSpan: CGFloat = 0
    private var walkOrigin: CGFloat = 0
    private func playbackID(_ id:String) -> String {
        if pack.hasPoses && !facingLeft && (id=="start" || id=="walk" || id=="stop") { return "right"+id }
        return id
    }
    var gaitClipTime: Double = 0

    // Game & Fullscreen Avoidance
    var refuge: CGRect?
    var shielded: Bool?
    var clearSince: Double?
    var snoozeUntil: Date?
    var playSession = PlaySession()
    var gameCache = GameCache<NSRunningApplication>()
    private(set) var appRules = [String:AppRule]()
    private var extraGames = Set<String>()

    var timer: Timer?
    var activityTimer: Timer?
    var previousTime: Double = 0

    var panelSize: NSSize { PetSizes.size(widthPt) }

    var sitPoint: CGPoint {
        CGPoint(
            x: position.x + panel.frame.width * CGFloat(pack.manifest.sitXFrac),
            y: position.y + panel.frame.height * CGFloat(pack.manifest.seatYFrac)
        )
    }

    var packCheck: UUID?
    let packQueue = DispatchQueue(label: "local.dereqina.pet3d.pack", qos: .userInitiated)
    var invalidSeatSince: Double?

    func installPack(_ loaded: PetPack, persist: Bool = true) {
        if persist { rememberPack(loaded.rootURL) }
        pack = loaded
        panel.colorSpace = loaded.hasPoses ? .sRGB : nil
        let now = PetRuntime.uptime()
        clearTravel()
        held = nil; dragged = false; queuedAction = nil
        interaction = CompanionInteraction(); facingLeft = false
        view.emote = nil
        view.clearDetail()
        view.dragTiltDeg = 0; view.currentImage = nil; view.sample = nil; view.endBlend()
        view.flipX = false; view.prevFlipX = false
        previousTime = now; nextVisitAt = now + 18; nextLifeAt = now + 14
        if let area = screen?.visibleFrame, refuge == nil {
            position.x = max(area.minX, min(area.maxX - panel.frame.width, position.x))
            position.y = floorOrigin(in:area)
            panel.setFrameOrigin(position)
            stateTimeLeft = PetRuntime.random(2.2...5.2)
        }
        if refuge != nil { enterState(.perched, clip: "perch", now: now) }
        else { enterState(.idle, clip: "idle", now: now) }
        panel.ignoresMouseEvents = true
        syncMenu()
    }

    // Optional session-only constraint. Never fall back to the main display.
    private(set) var secondaryKey: String?
    // MARK: - Lifecycle

    func loadPreferences(_ defaults: UserDefaults) {
        sizing = PetSizes.load(defaults)
        widthPt = sizing.fallback
        mode = CompanionMode.load(defaults)
        appRules = AppRule.load(defaults)
        extraGames = Set(appRules.filter { $0.value == .rest }.keys)
        showCloseButton = DesktopFlag.showCloseButton.read(defaults)
        emotesEnabled = DesktopFlag.emotesEnabled.read(defaults)
        lifeEnabled = DesktopFlag.lifeEnabled.read(defaults)
        strokesEnabled = DesktopFlag.strokesEnabled.read(defaults)
        lockClickThrough = DesktopFlag.lockClickThrough.read(defaults)
        followAllSpaces = DesktopFlag.followAllSpaces.read(defaults)
        pinned = DesktopFlag.pinned.read(defaults)
        approachCursor = DesktopFlag.approachCursor.read(defaults)
        seekSill = DesktopFlag.seekSill.read(defaults)
        exploreEnabled = approachCursor || seekSill
        responsive = DesktopFlag.responses.read(defaults)
        hoverChromeEnabled = DesktopFlag.hoverChrome.read(defaults)
        reduceMotionPreference = DesktopFlag.reduceMotion.stored(in: defaults)
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of:"--secondary-only") {
            guard args.indices.contains(i+1) else { exit(4) }
            secondaryKey = args[i+1]
            guard PetRuntime.screens().dropFirst().contains(where: allowed) else { exit(4) }
        }
        if !testing { loadHotkeys() }
        loadPreferences(PetRuntime.defaults)
        if args.contains("--start-pass-through") { lockClickThrough = true }
        refreshLoginItemStatus()
        if #available(macOS 12.0, *) {
            lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        onBatteryPower = isRunningOnBatteryPower()
        activeReminder = LocalReminder.load(PetRuntime.defaults)

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let candidate = loadStartupPack()
            DispatchQueue.main.async { [self] in finishLaunching(candidate) }
        }
    }

    private func finishLaunching(_ candidate: PetPack?) {
        guard let loaded = candidate ?? (testing ? nil : requestStartupPack()) else {
            fputs("ERROR: No valid pack available.\n", stderr)
            exit(testing ? 1 : 0)
        }
        pack = loaded

        if testing {
            runSelfTest()
            exit(0)
        }

        checkSessionScreen()
        loadPlacement(PetRuntime.defaults)
        panel = PetChromePanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.colorSpace = loaded.hasPoses ? .sRGB : nil
        applyPinnedLevels()
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        applyCollectionBehavior()
        view.companion = self
        panel.contentView = view

        // Floating top-right Close Pill (matching 2D 1.9.17)
        let btn = PetCloseButton(title: "關閉桌寵", target: self, action: #selector(quitApp))
        btn.image = PetIcons.glyph(.power, size: 14, color: .labelColor, template: true)
        btn.toolTip = "結束德蕾琪娜 3D 桌寵（也可從狀態列選單或懸停工具列的 × 操作）"
        btn.imagePosition = .imageLeading
        btn.bezelStyle = .rounded
        btn.font = .systemFont(ofSize: 13, weight: .medium)
        let btnSize = NSSize(width: max(108, btn.fittingSize.width + 12), height: 32)
        closePanel = PetChromePanel(
            contentRect: NSRect(origin: .zero, size: btnSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        closePanel.isOpaque = false
        closePanel.backgroundColor = .clear
        closePanel.hidesOnDeactivate = false
        closePanel.hasShadow = true
        applyPinnedLevels()
        applyCollectionBehavior()
        closePanel.contentView = btn

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        populate(menu, context: false)
        menu.delegate = self
        statusItem.menu = menu

        let now = PetRuntime.uptime()
        previousTime = now
        nextLifeAt = now + PetRuntime.random(14...28)
        nextVisitAt = now + PetRuntime.random(12...24)
        restoreLastPlacement()
        enterState(.idle, clip: "idle", now: now)
        positionCloseButton()

        NotificationCenter.default.addObserver(
            self, selector: #selector(displayChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        let ws = NSWorkspace.shared.notificationCenter
        observeMotionChanges(in: ws)
        for name in [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.didWakeNotification
        ] {
            ws.addObserver(self, selector: #selector(applicationsChanged(_:)), name: name, object: nil)
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(powerStateChanged),
            name: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil
        )
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask:[.warning,.critical],queue:.main)
        pressure.setEventHandler { [weak self] in
            self?.view.clearDetail()
            self?.pack?.trimCache()
        }
        self.pressure = pressure
        pressure.resume()
        registerGlobalHotkeys()
        refreshActivity()
        setupDiscoverabilityChrome()
        if !hotkeyNotice.isEmpty {
            showHint(hotkeyNotice, glyph: .info, seconds: 6)
        }
        if recoveryPending { handleRelaunchRecovery() }
    }

    func currentRecoveryState() -> Safety.RecoveryState {
        var state = Safety.RecoveryState()
        state.hidden = !status.interactive
        state.clickThrough = passThrough
        state.rulePass = ruleQuiet
        state.hoverOff = !hoverChromeEnabled
        state.menuBarHidden = statusItem?.isVisible == false
        // A manual hide also sets shielded. Ending it must run the usual routing scan.
        state.manuallyHidden = snoozeUntil != nil
        if let end = snoozeUntil {
            state.hideReason = end == .distantFuture ? "手動收起中" : "計時收起中"
        } else if foregroundRule == .hide { state.hideReason = "\(ruleName ?? "App") 規則要求隱藏" }
        else if shielded == true { state.hideReason = "遊戲或全螢幕避讓中，結束後會自動恢復" }
        else if refuge != nil { state.hideReason = "目前在其他螢幕休息，原螢幕仍在避讓" }
        var reasons = [String]()
        if lockClickThrough { reasons.append("手動持續穿透") }
        if temporaryUntil != nil { reasons.append("暫時穿透尚未結束") }
        if ruleQuiet { reasons.append("\(ruleName ?? "此 App") 要求安靜穿透，請切換 App 或修改規則") }
        state.passReason = reasons.joined(separator: "、")
        return state
    }

    private var recoveryPending = false

    // Finder normally sends a reopen event to the running app without launching another process.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        handleRelaunchRecovery()
        return false
    }

    @objc func handleRelaunchRecovery() {
        guard panel != nil else {
            recoveryPending = true
            return
        }
        recoveryPending = false
        if let modal = NSApp.modalWindow {
            NSApp.activate(ignoringOtherApps: true)
            modal.makeKeyAndOrderFront(nil)
            return
        }
        let state = currentRecoveryState()
        let summary = Safety.recoverySummary(state)
        showHint(summary, glyph: .info, seconds: 5)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "德蕾琪娜 3D · 恢復控制"
        alert.informativeText = summary
        let reveal = alert.addButton(withTitle: "顯示角色")
        let restore = alert.addButton(withTitle: "恢復互動")
        alert.addButton(withTitle: "查看生效規則")
        alert.addButton(withTitle: "結束")
        let close = alert.addButton(withTitle: "關閉")
        reveal.isEnabled = Safety.canRevealCharacter(state)
        restore.isEnabled = Safety.canRestoreInteraction(state)
        close.keyEquivalent = "\u{1b}"
        let response = alert.runModal()
        if response == .alertFirstButtonReturn { recoverShowCharacter() }
        else if response == .alertSecondButtonReturn { recoverInteraction() }
        else if response == .alertThirdButtonReturn { showActiveRules() }
        else if response.rawValue == NSApplication.ModalResponse.alertThirdButtonReturn.rawValue + 1 { quitApp() }
    }

    @objc func recoverShowCharacter() {
        let state = currentRecoveryState()
        if !Safety.canRevealCharacter(state) {
            showHint(state.hideReason.isEmpty ? "目前沒有可手動恢復的隱藏狀態" : state.hideReason, glyph: .info, seconds: 4)
            return
        }
        toggleSnooze()
    }

    @objc func recoverInteraction() {
        let state = currentRecoveryState()
        if !Safety.canRestoreInteraction(state) {
            showHint(state.passReason.isEmpty ? "目前沒有可手動解除的穿透" : state.passReason, glyph: .info, seconds: 4)
            return
        }
        if temporaryUntil != nil { endTemporaryPass() }
        else if lockClickThrough { toggleLockClickThrough() }
        syncMenu()
    }

    @objc func showActiveRules() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "生效規則"
        alert.informativeText = Safety.recoverySummary(currentRecoveryState())
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }

    var status: CompanionStatus {
        if let end = snoozeUntil { return .snoozed(end) }
        if refuge != nil { return .resting }
        if shielded == true { return foregroundRule == .hide ? .appHidden : .avoiding }
        if seat != nil { return .seated }
        return .active(ruleQuiet ? .quiet : mode)
    }

    var selectedWidth: Int { deferredSize ?? widthPt }
    var canAdjustWidth: Bool { status.interactive && screen != nil && refuge == nil }
    func actionName(_ id: String) -> String {
        switch id {
        case "greeting": return "打招呼"
        case "tuck": return "整理頭髮"
        case "stretch": return "伸懶腰"
        case "look": return "轉頭看看"
        case "nuzzle": return "歪頭笑"
        case "boot","leftboot": return "看看靴子"
        case "drowsy": return "打瞌睡"
        default: return "互動"
        }
    }

    var activityName: String {
        guard status.interactive else { return status.title }
        if dragged { return "拖曳中" }
        switch state {
        case .rising: return "正在起身"
        case .hopping: return "跳上窗沿"
        case .falling: return "下落中"
        case .landing: return "落地緩衝"
        case .sitDown: return "正在坐下"
        case .perched where activeClipID=="swing": return "晃腿看風景"
        case .perched where activeClipID=="seatpat": return "坐著回應"
        case .perched: return view.insideShelf ? "靠窗內側坐著" : "坐在窗沿"
        case .startWalk, .walk: return approaching != nil ? "靠近游標" : (visit != nil ? "去窗邊坐坐" : "散步中")
        case .stopWalk: return "正在收步"
        case .action: return actionName(activeClipID)
        case .idle where view.sample?.clip.spec.id == "gaze" || view.sample?.clip.spec.id == "breath": return "看著游標"
        case .idle where social.stage == 2: return "午休中"
        default: return status.title
        }
    }

    @objc func cancelQueuedAction() { queuedAction = nil; syncMenu() }

    func respond(_ glyph: String, _ color: NSColor) {
        guard emotesEnabled, !quiet, !passThrough, status.interactive else { return }
        view.emote = EmoteParticle(text:glyph, color:color, startXFrac:0.72, startYFrac:0.69, driftX:3)
    }

    // Temporary pass-through never writes the user's permanent setting.
    @objc func temporaryPass() { startTemporaryPass(until: PetRuntime.now().addingTimeInterval(600)) }
    var canStartTemporaryPass: Bool { !passThrough && status.interactive && held == nil }
    func startTemporaryPass(until end: Date) {
        guard canStartTemporaryPass, end > PetRuntime.now() else { return }
        cancelTap()
        interaction.interrupt()
        view.emote = nil
        temporaryUntil = end
        refreshPointerControls()
        announcePassThroughChange()
    }

    @objc func endTemporaryPass() {
        temporaryUntil = nil
        refreshPointerControls()
        announcePassThroughChange()
    }

    func expirePass(at now: Date) {
        if let end = temporaryUntil, now >= end { endTemporaryPass() }
    }

    func currentStatusInput() -> Product.StatusInput {
        var input = Product.StatusInput()
        input.modeTitle = mode.title
        input.screenName = screen?.localizedName ?? "主螢幕"
        input.appName = ruleName ?? ""
        if let pending = queuedAction {
            let prefix: String
            if walking { prefix = "收步後" }
            else if state == .rising { prefix = "起身後" }
            else if inDescent { prefix = "落地後" }
            else { prefix = "接著" }
            input.queuedAction = prefix + actionName(pending)
        }
        if let end = snoozeUntil {
            input.hiddenManual = true
            if end != .distantFuture {
                input.hideMinutesLeft = max(1, Int(ceil(end.timeIntervalSince(PetRuntime.now()) / 60)))
            }
        }
        input.hiddenByApp = snoozeUntil == nil && foregroundRule == .hide
        input.hiddenByAvoidance = snoozeUntil == nil && (shielded == true || refuge != nil) && foregroundRule != .hide
        input.passManual = lockClickThrough
        input.passTimed = temporaryUntil != nil
        input.passRule = ruleQuiet
        input.originalScreenMissing = originalScreenMissing
        input.onMainAfterFallback = originalScreenMissing
        input.perched = seat != nil
        input.stayOnSill = stayOnSill
        return input
    }

    func syncMenu() {
        settingsWindow?.updateLifeNotice()
        settingsWindow?.updatePlacement()
        let summary = Product.statusSummary(currentStatusInput())
        updateStatusIcon()
        if let button = statusItem?.button {
            if !button.title.isEmpty { button.title = "" }
            if button.imagePosition != .imageOnly { button.imagePosition = .imageOnly }
            let banner = reminderBanner.map { " · " + $0.text } ?? ""
            let info = summary + " · " + activityName + banner
            if button.toolTip != info {
                button.toolTip = info
                button.setAccessibilityLabel("德蕾琪娜 3D")
                button.setAccessibilityValue(summary)
                button.image?.accessibilityDescription = summary
                button.setAccessibilityHelp(info)
            }
        }
        announceOnce(summary)
        guard let closePanel else { return }
        let visible = !desktopChangePending && status.interactive && showCloseButton && !passThrough && panel.isVisible
        if visible != closePanel.isVisible {
            if visible { positionCloseButton(); closePanel.orderFrontRegardless() }
            else { closePanel.orderOut(nil) }
        }
    }

    // MARK: - 懸停工具列、提示膠囊與狀態列圖示

    var hoverPanel: NSPanel?
    var hoverBar: PetHoverBarView?
    var hintPanel: NSPanel?
    var hintView: PetHintView?
    var hintHideAt: Double = 0
    var hoverChromeEnabled = true
    var batteryPillEnabled = PetRuntime.defaults.object(forKey: "pet.hoyolab.hoverPill") as? Bool ?? true
    private var lastStatusIconKey = ""
    private var lastBatteryPillAt: Double = 0

    func setupDiscoverabilityChrome() {
        let bar = PetHoverBarView(frame: NSRect(origin: .zero, size: PetHoverBarView.barSize))
        bar.owner = self
        let hp = PetChromePanel(contentRect: bar.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hp.isOpaque = false
        hp.backgroundColor = .clear
        hp.hasShadow = true
        hp.hidesOnDeactivate = false
        hp.contentView = bar
        hp.ignoresMouseEvents = true
        hp.alphaValue = 0
        hoverPanel = hp
        hoverBar = bar

        let hint = PetHintView(frame: NSRect(x: 0, y: 0, width: 240, height: 30))
        let tp = PetChromePanel(contentRect: hint.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        tp.isOpaque = false
        tp.backgroundColor = .clear
        tp.hasShadow = true
        tp.hidesOnDeactivate = false
        tp.ignoresMouseEvents = true
        tp.contentView = hint
        tp.alphaValue = 0
        hintPanel = tp
        hintView = hint
        applyPinnedLevels()
        applyCollectionBehavior()

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.maybeShowIntroHint()
        }
        startHoYoLABIfLinked()
    }

    @objc func toggleHoverChrome() {
        hoverChromeEnabled.toggle()
        DesktopFlag.hoverChrome.save(hoverChromeEnabled, to: PetRuntime.defaults)
        if !hoverChromeEnabled { setHoverBar(visible: false, animated: false) }
        syncMenu()
    }

    @objc func toggleBatteryPill() {
        batteryPillEnabled.toggle()
        PetRuntime.defaults.set(batteryPillEnabled, forKey: "pet.hoyolab.hoverPill")
        syncMenu()
    }

    private func fade(_ window: NSWindow?, to alpha: CGFloat, animated: Bool, orderOutAtEnd: Bool) {
        guard let window else { return }
        if alpha > 0 && !window.isVisible { window.alphaValue = 0; window.orderFrontRegardless() }
        if !animated || reduceMotionEnabled {
            window.alphaValue = alpha
            if orderOutAtEnd && alpha == 0 { window.orderOut(nil) }
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = alpha > 0 ? 0.16 : 0.22
            window.animator().alphaValue = alpha
        }, completionHandler: {
            if orderOutAtEnd && window.alphaValue <= 0.01 { window.orderOut(nil) }
        })
    }

    func setHoverBar(visible: Bool, animated: Bool = true) {
        guard let hp = hoverPanel else { return }
        if visible {
            hp.ignoresMouseEvents = false
            positionHoverBar()
            hoverBar?.needsDisplay = true
            if !hp.isVisible || hp.alphaValue < 0.99 { fade(hp, to: 1, animated: animated, orderOutAtEnd: false) }
        } else {
            hoverBar?.resetHover()
            let wasInteractive = !hp.ignoresMouseEvents
            hp.ignoresMouseEvents = true
            if hp.isVisible && (wasInteractive || !animated) {
                fade(hp, to: 0, animated: animated, orderOutAtEnd: true)
            }
        }
    }

    /// 放在她頭頂上方；若頭頂空間不足（坐在畫面頂端附近）改放身體右側。
    private func positionHoverBar() {
        guard let hp = hoverPanel, let panel else { return }
        let size = hp.frame.size
        let area = (screen ?? PetRuntime.screens().first)?.visibleFrame ?? panel.frame
        var origin = NSPoint(x: panel.frame.midX - size.width / 2, y: panel.frame.maxY + 6)
        let faceTop = panel.frame.minY + panel.frame.height * 0.62
        if origin.y + size.height > area.maxY || origin.y < faceTop {
            origin = NSPoint(x: panel.frame.maxX + 8, y: panel.frame.minY + panel.frame.height * 0.18)
            if origin.x + size.width > area.maxX { origin.x = panel.frame.minX - size.width - 8 }
            if origin.y + size.height > area.maxY { origin.y = area.maxY - size.height - 2 }
        }
        origin.x = min(max(area.minX + 2, origin.x), area.maxX - size.width - 2)
        origin.y = min(max(area.minY + 2, origin.y), area.maxY - size.height - 2)
        origin = avoidingTitlebar(origin, size:size, in:area)
        if hp.frame.origin != origin { hp.setFrameOrigin(origin) }
    }

    func avoidingTitlebar(_ origin: CGPoint, size: CGSize, in area: CGRect) -> CGPoint {
        guard seat != nil else { return origin }
        let strip = Safety.titlebarStrip(trackedWindow)
        guard strip.intersects(CGRect(origin:origin, size:size)) else { return origin }
        let above = strip.maxY + 2
        let y = above + size.height <= area.maxY - 2 ? above : strip.minY - size.height - 2
        return CGPoint(x:origin.x, y:y)
    }

    @objc func showUsageHelp() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "德蕾琪娜 3D · 操作說明"
        alert.informativeText = """
        • 開啟選單：在她身上按右鍵或 Control 點按、把滑鼠停在她身上再按頭頂的「⋯」，或點螢幕頂端狀態列的角色圖示。
        • 互動：點帽子、衣袖、靴子或身體有不同反應；把游標停在帽子或頭頂輕輕來回，或輕點頭頂，就可以摸頭。坐下時也可以摸頭。
        • 拖曳：按住她拖到窗沿或架子邊緣，出現青色導引線時放手就會坐下。
        • 滑鼠穿透與收起：預設不佔用系統快捷鍵，可在設定裡指定。穿透中請從狀態列選單恢復。
        • 若角色收起或穿透後找不到，再打開一次 App 即可叫出恢復控制。
        • 結束：狀態列選單最下方「結束德蕾琪娜 3D」，或懸停工具列的電源按鈕。
        """
        alert.addButton(withTitle: "知道了")
        alert.addButton(withTitle: "重播操作提示")
        if alert.runModal() == .alertSecondButtonReturn { replayIntroHint() }
    }

    func updateHoverChrome(cursor: CGPoint, now: Double) {
        guard let hp = hoverPanel, let hoverBar, let panel else { return }
        if hintHideAt > 0 && now >= hintHideAt {
            hintHideAt = 0
            fade(hintPanel, to: 0, animated: true, orderOutAtEnd: true)
        }
        if let hintPanel, hintPanel.isVisible { positionHint() }
        let overlay = Safety.resolveOverlay(manualPass: lockClickThrough, timedPass: temporaryUntil != nil, rulePass: ruleQuiet,
                                            hidden: !status.interactive || !panel.isVisible, hoverEnabled: hoverChromeEnabled,
                                            interactive: status.interactive, held: held != nil, menuOpen: menuOpen)
        if let closePanel, closePanel.ignoresMouseEvents != overlay.closeIgnoresMouse {
            closePanel.ignoresMouseEvents = overlay.closeIgnoresMouse
        }
        let outsideDrag = PetRuntime.buttons() != 0 && held == nil && !hoverBar.isPressingButton
        let available = overlay.showHoverBar && !dragged && !outsideDrag
        let near = !outsideDrag && panel.frame.insetBy(dx: -14, dy: -14).contains(cursor)
        let onBar = hp.isVisible && !hp.ignoresMouseEvents && hp.alphaValue > 0.05 && hp.frame.insetBy(dx: -6, dy: -6).contains(cursor)
        let trackingBar = available && hoverBar.tracking
        if trackingBar && !hoverBar.isPressingButton { positionHoverBar() }
        let protected = isProtectedTitlebar(cursor)
        let toward = trackingBar && !protected && Product.towardToolbar(cursor: cursor, character: panel.frame, bar: hp.frame)
        var sample = Product.HoverSample()
        sample.now = now
        sample.allowed = available
        sample.nearCharacter = near && !protected
        sample.onBar = onBar
        sample.towardBar = toward
        let show = hoverBar.updateHover(sample)
        if batteryPillEnabled && hoyolabLinked && near && !passThrough, let live = hoyolabLive(),
           hintPanel?.isVisible != true || hintView?.batteryFraction == nil {
            if now - lastBatteryPillAt > 8 {
                lastBatteryPillAt = now
                let text = hoyolabStatusLine(compact: true)
                showHint(text, glyph: .battery, seconds: 4, batteryFraction: CGFloat(live.current) / CGFloat(max(1, live.max)))
            }
        } else if !near {
            lastBatteryPillAt = 0
        }
        if show {
            if !hp.isVisible || hp.ignoresMouseEvents { setHoverBar(visible: true) }
            else if !trackingBar { positionHoverBar() }
        } else if hp.isVisible && !hp.ignoresMouseEvents {
            setHoverBar(visible: false)
        }
        maybeShowIntroHint()
    }

    func hideHoverChrome() {
        setHoverBar(visible: false, animated: false)
        fade(hintPanel, to: 0, animated: false, orderOutAtEnd: true)
        hintHideAt = 0
    }

    func hoverBarActivated(_ index: Int, anchor: NSView) {
        guard hoverBar?.canActivate == true else { return }
        switch index {
        case 0:
            openPetMenu(anchor: anchor)
        case 1:
            hotkeyTogglePassThrough()
        case 2:
            toggleHideShow()
        case 3:
            quitApp()
        default:
            return
        }
    }

    private func positionHint() {
        guard let tp = hintPanel, let panel else { return }
        let size = tp.frame.size
        let area = (screen ?? PetRuntime.screens().first)?.visibleFrame ?? panel.frame
        var y = panel.frame.maxY - size.height * 0.1
        if hoverPanel?.isVisible == true { y = panel.frame.maxY + PetHoverBarView.barSize.height * 0.9 }
        if y + size.height > area.maxY { y = panel.frame.minY + panel.frame.height * 0.55 }
        let x = min(max(area.minX + 2, panel.frame.midX - size.width / 2), area.maxX - size.width - 2)
        tp.setFrameOrigin(NSPoint(x: x, y: min(y, area.maxY - size.height - 2)))
    }

    func showHint(_ text: String, glyph: PetGlyph, seconds: Double, accent: NSColor = PetIcons.lime, batteryFraction: CGFloat? = nil) {
        guard status.interactive, let tp = hintPanel, let hintView, panel?.isVisible == true else { return }
        hintView.text = text
        hintView.glyph = glyph
        hintView.accent = accent
        hintView.batteryFraction = batteryFraction
        let limit = (screen?.visibleFrame.width ?? 540) - 8
        let width = min(PetHintView.width(for: text), max(80, limit))
        tp.setContentSize(NSSize(width: width, height: 30))
        hintView.frame = NSRect(x: 0, y: 0, width: width, height: 30)
        hintView.needsDisplay = true
        positionHint()
        fade(tp, to: 1, animated: true, orderOutAtEnd: false)
        hintHideAt = PetRuntime.uptime() + seconds
    }

    func announcePassThroughChange() {
        guard hoverPanel != nil else { return }
        if passThrough {
            let pass = Safety.advertisedLabel(passHotkey)
            let how = ruleQuiet ? "目前 App 規則生效中" : (pass.isEmpty ? "從狀態列選單恢復" : "按 \(pass) 或從狀態列選單恢復")
            showHint("穿透中 · " + how, glyph: .passThrough, seconds: 3.0, accent: NSColor(srgbRed: 1.0, green: 0.72, blue: 0.25, alpha: 1))
        } else {
            showHint("已恢復互動", glyph: .check, seconds: 1.6)
        }
    }

    func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let indicator: NSColor?
        if status.interactive && passThrough { indicator = NSColor(srgbRed: 1.0, green: 0.62, blue: 0.15, alpha: 1) }
        else if activeReminder != nil { indicator = PetIcons.lime }
        else if energy.confirmedFull { indicator = PetIcons.limeSoft }
        else { indicator = nil }
        let key = (indicator?.description ?? "-") + "|" + (status.interactive ? "1" : "0")
        guard key != lastStatusIconKey else { return }
        lastStatusIconKey = key
        let image = PetIcons.statusIcon(indicator: indicator)
        image.accessibilityDescription = Product.statusSummary(currentStatusInput())
        button.image = image
        button.imagePosition = .imageOnly
    }

    // MARK: - HoYoLAB 絕區零電量連動

    let energy: EnergySession
    init(energy: EnergySession = EnergySession()) {
        self.energy = energy
        super.init()
    }
    var hoyolabTimer: Timer?
    var hoyolabLinked: Bool { energy.linked }
    var hoyolabMax: Int { energy.snapshot?.max ?? 240 }
    func hoyolabLive() -> EnergySnapshot.Live? { energy.snapshot?.live(at: Date()) }

    static func durationText(_ seconds: Int) -> String {
        let mins = max(1, (seconds + 59) / 60)
        let h = mins / 60, m = mins % 60
        if h > 0 { return m > 0 ? "\(h) 小時 \(m) 分" : "\(h) 小時" }
        return "\(m) 分"
    }

    func energyFreshnessLine() -> String { energy.freshnessLine() }

    func hoyolabStatusLine(compact: Bool = false) -> String {
        guard hoyolabLinked else {
            if energy.needsCleanup { return "已停止同步，鑰匙圈待清理。請重試清除。" }
            return energy.offline ? "完全離線 · 尚未連動" : "尚未連動 HoYoLAB"
        }
        guard let live = hoyolabLive() else {
            if energy.offline { return "完全離線 · 尚未取得電量" }
            return energy.fetching ? "正在讀取 HoYoLAB…" : (energy.error ?? "尚未取得電量")
        }
        let percent = compact ? "" : "（\(100 * live.current / live.max)%）"
        let value = (energy.temporary ? "本次 · " : "") + "電量 \(live.current)/\(live.max)\(percent) · "
        let fresh = energy.freshnessLine(compact: compact)
        if energy.confirmedFull {
            return value + "已回滿 · " + fresh
        }
        if live.current >= live.max { return value + "推算已滿，待同步確認 · " + fresh }
        guard let left = live.secondsToFull else { return value + "回滿時間未知 · " + fresh }
        let estimate = value + "約 \(Self.durationText(left))後滿"
        if compact { return estimate + " · " + fresh }
        let fullAt = Date(timeIntervalSinceNow: Double(left))
        let style: DateFormatter.Style = Calendar.current.isDateInToday(fullAt) ? .none : .short
        let clock = DateFormatter.localizedString(from: fullAt, dateStyle: style, timeStyle: .short)
        return estimate + "（\(clock)） · " + fresh
    }

    func startHoYoLABIfLinked() {
        guard hoyolabLinked, !testing else { return }
        energy.updated = { [weak self] in
            self?.checkHoYoLABFull()
            self?.syncMenu()
            self?.settingsWindow?.updateEnergyStatus()
        }
        updateEnergySchedule()
    }

    // Start only after the first display decision. A hidden game refuge and
    // a manual snooze share the same background policy.
    func updateEnergySchedule() {
        guard hoyolabLinked, !testing else { return }
        let wasFetching = energy.fetching
        energy.setHidden(shielded != false || refuge != nil || snoozeUntil != nil)
        if wasFetching && !energy.fetching {
            refreshingReminder = nil
            settingsWindow?.updateEnergyStatus()
        }
        guard !screensAsleep, energy.backgroundAllowed, energy.updated != nil else {
            hoyolabTimer?.invalidate()
            hoyolabTimer = nil
            return
        }
        guard hoyolabTimer == nil else { return }
        let t = Timer(timeInterval: 30, target: self, selector: #selector(hoyolabTick), userInfo: nil, repeats: true)
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        hoyolabTimer = t
        energy.refresh()
        settingsWindow?.updateEnergyStatus()
    }

    @objc func toggleOffline() {
        energy.setOffline(!energy.offline)
        refreshingReminder = nil
        clearEnergyHint()
        updateEnergySchedule()
        checkReminders(now:PetRuntime.uptime())
        settingsWindow?.reloadReminders()
        syncMenu()
    }

    @objc func toggleHiddenSync() {
        energy.setPauseWhenHidden(!energy.pauseWhenHidden)
        if !energy.fetching { refreshingReminder = nil }
        updateEnergySchedule()
        settingsWindow?.reloadReminders()
        syncMenu()
    }

    @objc func hoyolabTick() {
        guard hoyolabLinked, !screensAsleep, energy.backgroundAllowed else { return }
        energy.refresh()
        checkHoYoLABFull()
        if statusItem?.button != nil { syncMenu() }
    }

    @discardableResult
    private func checkHoYoLABFull() -> Bool {
        let pending = activeReminder.map { $0.kind == .zzzBattery && $0.fireAt <= Date() } ?? false
        guard let maximum = energy.consumeFullNotice(visible: canPresentReminder && !pending) else { return false }
        if emotesEnabled {
            view.emote = EmoteParticle(text: "⚡️", color: PetIcons.lime, duration: 3.2, startXFrac: 0.70, startYFrac: 0.70, driftX: 4)
        }
        showHint("絕區零電量已回滿（\(maximum)/\(maximum)）", glyph: .battery, seconds: 6, batteryFraction: 1)
        if state == .idle && seat == nil && !quiet && !passThrough && !reduceMotionEnabled {
            facingLeft = false
            enterState(.action, clip: "greeting", now: PetRuntime.uptime(), autonomous:true)
        }
        return true
    }

    @objc func refreshHoYoLABFromMenu() {
        guard !screensAsleep, !energy.offline, hoyolabLinked, !energy.requiresRelink else { return }
        if energy.pause != nil {
            let alert = NSAlert()
            alert.messageText = "允許桌寵讀取已儲存的連動資料？"
            alert.informativeText = "macOS 可能要求登入鑰匙圈的密碼。舊版分開存放兩筆資料，可能各要求一次授權。取消後會暫停同步，其他桌寵功能不受影響。"
            alert.addButton(withTitle: "繼續")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        energy.refresh(force: true, userInitiated: true)
        settingsWindow?.updateEnergyStatus()
    }

    private func clearEnergyHint() {
        lastBatteryPillAt = 0
        if hintView?.glyph == .battery {
            hintPanel?.orderOut(nil)
            hintView?.batteryFraction = nil
            hintHideAt = 0
        }
    }

    @objc func unlinkHoYoLAB() {
        guard hoyolabLinked || energy.needsCleanup else { return }
        if hoyolabLinked {
            let alert = NSAlert()
            alert.messageText = "解除目前帳號 \(energy.maskedRole)？"
            alert.informativeText = energy.temporary
                ? "將清除本次連動資料和電量快照。更換帳號需重新連動。"
                : "將停止同步，清除此裝置上的連動憑證與電量快照。更換帳號或改用僅本次連動，請在清除後重新連動。"
            alert.addButton(withTitle:"取消")
            alert.addButton(withTitle:"解除並清除").hasDestructiveAction = true
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        refreshingReminder = nil
        hoyolabTimer?.invalidate()
        hoyolabTimer = nil
        let result = energy.unlink()
        energy.updated = nil
        clearEnergyHint()
        reminderBanner = nil
        view.emote = nil
        settingsWindow?.reloadReminders()
        if !result.ok {
            showHint(result.error, glyph: .info, seconds: 5)
        }
        syncMenu()
    }

    private final class HoYoLABServerBinder: NSObject, NSTextFieldDelegate {
        weak var uid: NSTextField?
        weak var server: NSPopUpButton?
        var userPicked: Bool
        init(uid: NSTextField, server: NSPopUpButton, userPicked: Bool) {
            self.uid = uid
            self.server = server
            self.userPicked = userPicked
        }
        func applyGuess() {
            guard !userPicked, let uid, let server else { return }
            let role = uid.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let current = (server.selectedItem?.representedObject as? String) ?? "prod_gf_jp"
            let suggested = ZZZServer.suggested(uid: role, current: current, userPicked: false)
            if let idx = ZZZServer.all.firstIndex(where: { $0.code == suggested }) { server.selectItem(at: idx) }
        }
        func controlTextDidChange(_ obj: Notification) { applyGuess() }
        @objc func serverChanged(_ sender: NSPopUpButton) { userPicked = true }
    }

    @objc func setupHoYoLAB() {
        guard energy.canLink else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "連動 HoYoLAB 即時電量"
        alert.informativeText = """
        這是非官方工具，連動可能涉及服務條款與帳號風險。也可改用手動電量估算。請勿輸入密碼。

        「測試連線」和「驗證並連動」都會將 UID、伺服器及 Cookie 憑證 ltuid_v2、ltoken_v2 傳給 HoYoLAB（sg-act-public-api.hoyolab.com）。取消無法撤回已送出的資料。

        測試不儲存。連動成功後，憑證存入鑰匙圈，角色資料與電量存入本機偏好。勾選「僅本次連動」只在記憶體保留資料，退出後即解除。
        """
        let grid = NSGridView(numberOfColumns: 2, rows: 0)
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        let uid = NSTextField(string: "")
        uid.placeholderString = "遊戲內 UID，例如 13xxxxxxxx"
        let server = NSPopUpButton(frame: .zero, pullsDown: false)
        for s in ZZZServer.all { server.addItem(withTitle: s.title); server.lastItem?.representedObject = s.code }
        if let idx = ZZZServer.all.firstIndex(where: { $0.code == energy.server }) { server.selectItem(at: idx) }
        let ltuid = NSSecureTextField(string: "")
        ltuid.placeholderString = "ltuid_v2"
        let ltoken = NSSecureTextField(string: "")
        ltoken.placeholderString = "ltoken_v2"
        for field in [uid, ltuid, ltoken] { field.widthAnchor.constraint(equalToConstant: 260).isActive = true }
        grid.addRow(with: [NSTextField(labelWithString: "UID（role_id）"), uid])
        grid.addRow(with: [NSTextField(labelWithString: "伺服器"), server])
        grid.addRow(with: [NSTextField(labelWithString: "ltuid_v2"), ltuid])
        grid.addRow(with: [NSTextField(labelWithString: "ltoken_v2"), ltoken])
        let statusLabel = NSTextField(wrappingLabelWithString: " ")
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.widthAnchor.constraint(equalToConstant: 360).isActive = true
        let sessionOnly = NSButton(checkboxWithTitle: "僅本次連動（不存鑰匙圈，退出後即解除）", target: nil, action: nil)
        let stack = NSStackView(views: [grid, sessionOnly, statusLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.frame = NSRect(x: 0, y: 0, width: 410, height: 214)
        alert.accessoryView = stack
        alert.addButton(withTitle: "驗證並連動")
        alert.addButton(withTitle: "測試連線")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = uid

        let binder = HoYoLABServerBinder(uid: uid, server: server, userPicked: false)
        defer { withExtendedLifetime(binder) {} }
        uid.delegate = binder
        server.target = binder
        server.action = #selector(HoYoLABServerBinder.serverChanged(_:))
        binder.applyGuess()

        func inputs() -> (String, String, String, String)? {
            let role = uid.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !role.isEmpty, role.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let (finalID, token) = HoYoLABZZZ.credentials(id: ltuid.stringValue, token: ltoken.stringValue)
            else { return nil }
            let code = ZZZServer.saved((server.selectedItem?.representedObject as? String) ?? "prod_gf_jp")
            return (role, code, finalID, token)
        }

        let controls: [NSControl] = [uid, server, ltuid, ltoken, sessionOnly, alert.buttons[0], alert.buttons[1]]
        var pending = false
        var cancelVerification: (() -> Void)?
        var saved = false
        defer {
            if pending {
                pending = false
                cancelVerification?()
            }
            ltuid.stringValue = ""
            ltoken.stringValue = ""
        }
        while true {
            let response = alert.runModal()
            if saved { return }
            guard !pending, response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else { return }
            guard let (role, code, id, token) = inputs() else {
                statusLabel.stringValue = "請檢查數字 UID 和兩個連動欄位，不需輸入密碼。"
                statusLabel.textColor = .systemRed
                continue
            }
            pending = true
            controls.forEach { $0.isEnabled = false }
            statusLabel.stringValue = "正在驗證 HoYoLAB…"
            statusLabel.textColor = .secondaryLabelColor
            cancelVerification = energy.verify(role: role, server: code, id: id, token: token) { [weak self] result in
                guard pending, let self else { return }
                defer {
                    pending = false
                    controls.forEach { $0.isEnabled = true }
                }
                do {
                    let note = try result.get()
                    if response == .alertSecondButtonReturn {
                        statusLabel.stringValue = "連線成功 · 電量 \(note.current)/\(note.max)（尚未儲存）"
                        statusLabel.textColor = .systemGreen
                        return
                    }
                    try self.energy.link(role: role, server: code, id: id, token: token, verified: note, remember: sessionOnly.state != .on)
                    self.clearEnergyHint()
                    self.startHoYoLABIfLinked()
                    self.settingsWindow?.reload()
                    self.syncMenu()
                    saved = true
                    if NSApp.modalWindow === alert.window { NSApp.stopModal(withCode: .OK) }
                } catch {
                    switch error {
                    case PetKeychain.Failure.status(errSecUserCanceled):
                        statusLabel.stringValue = "HoYoLAB 驗證成功。已取消儲存，可勾選「僅本次連動」。"
                    case PetKeychain.Failure.status(errSecAuthFailed), PetKeychain.Failure.status(errSecInteractionNotAllowed):
                        statusLabel.stringValue = "HoYoLAB 驗證成功。Mac 鑰匙圈未授權，可勾選「僅本次連動」。"
                    case is PetKeychain.Failure:
                        statusLabel.stringValue = "HoYoLAB 驗證成功，鑰匙圈未儲存。可勾選「僅本次連動」。"
                    default:
                        statusLabel.stringValue = (error as? ZZZNoteError ?? .network).localizedDescription
                    }
                    statusLabel.textColor = .systemRed
                }
            }
        }
    }

    func addZZZBatteryMenu(_ m: NSMenu, add: (NSMenu, String, String, Selector?) -> NSMenuItem, group: (NSMenu, String, String) -> NSMenu) {
        let sub = group(m, "絕區零電量", "bolt.fill")
        add(sub, "完全離線", "", #selector(toggleOffline)).state = energy.offline ? .on : .off
        let pause = add(sub, "收起時停止同步", "", #selector(toggleHiddenSync))
        pause.state = energy.pauseWhenHidden ? .on : .off
        pause.isEnabled = !energy.offline
        sub.addItem(.separator())
        if hoyolabLinked {
            let line = add(sub, hoyolabStatusLine(), "", nil)
            line.isEnabled = false
            if let live = hoyolabLive() {
                line.image = PetIcons.zzzBattery(current: live.current, max: live.max)
            } else {
                line.image = PetIcons.zzzBattery(current: nil)
            }
            if !energy.offline, let error = energy.error, energy.snapshot != nil {
                let e = add(sub, "⚠︎ " + error, "", nil)
                e.isEnabled = false
            }
            var extras: [String] = []
            if let v = energy.vitality { extras.append("每日活躍 \(v.0)/\(v.1)") }
            if let c = energy.cardSign { extras.append(c ? "刮刮卡已完成" : "刮刮卡未完成") }
            if let s = energy.videoStore { extras.append("錄影帶店 " + s) }
            if !extras.isEmpty { add(sub, extras.joined(separator: " · "), "", nil).isEnabled = false }
            add(sub, energy.accountLabel, "", nil).isEnabled = false
            sub.addItem(.separator())
            add(sub, energy.fetching ? "重新整理中…" : energy.retryTitle, "refresh", #selector(refreshHoYoLABFromMenu)).isEnabled = !energy.fetching && !energy.offline && !energy.requiresRelink
            add(sub, "懸停時顯示電量膠囊", "", #selector(toggleBatteryPill)).state = batteryPillEnabled ? .on : .off
            _ = add(sub, energy.unlinkTitle, "", #selector(unlinkHoYoLAB))
        } else {
            if energy.needsCleanup {
                _ = add(sub, "重試清除鑰匙圈資料…", "", #selector(unlinkHoYoLAB))
            } else {
                add(sub, "連動 HoYoLAB 即時電量…", "", #selector(setupHoYoLAB)).isEnabled = energy.canLink
            }
        }
        sub.addItem(.separator())
        _ = add(sub, "手動輸入目前電量…", "timer", #selector(promptZZZBatteryReminder))
    }

    // MARK: - Menu Actions

    private var walking: Bool { state.walking }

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

    private func applyPinnedLevels() {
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
    private var screensAsleep = false
    private func scheduleActivity() {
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
    private(set) var introReplayPending = false
    private lazy var introSeen = PetRuntime.defaults.bool(forKey: "pet.seenIntroHint")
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

    private func saveSizes() {
        sizeSaveTimer?.invalidate()
        sizeSaveTimer = nil
        sizing.save(PetRuntime.defaults)
    }
    // Write once after a continuous adjustment, even when the menu stays open.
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
        hoyolabTimer?.invalidate(); hoyolabTimer = nil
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

    // Keep the unrounded anchor in model coordinates. AppKit otherwise
    // floors a fractional origin when moving a borderless window.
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

    private func flushSize() {
        guard let pt=deferredSize, !sizeBusy, let display=screen, status.interactive,
              shielded == false, refuge == nil else { return }
        updateWidth(pt,in:display)
    }

    func rememberedWidth(_ display:NSScreen) -> Int {
        sizing.width(screenKey(display))
    }

    // A change of display consumes any pending size on its original display.
    // Temporary refuge reads preferences but never saves over them.
    func adoptWidth(_ pt:Int) {
        deferredSize = nil
        guard widthPt != pt else { return }
        widthPt = pt
        if pt <= 144 { view.clearDetail() }
    }

    func floorOrigin(in area:CGRect) -> CGFloat {
        // All sizes share the visible sole line of the 144 pt pose.
        let inset = 4 + (156-panelSize.height)*CGFloat(pack.manifest.footYFrac)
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

    // MARK: - Multi-Monitor, Screen Bounds & Game Avoidance

    func setRule(_ identifier:String, _ rule:AppRule) {
        let id = identifier.lowercased()
        guard !id.isEmpty, id != Bundle.main.bundleIdentifier?.lowercased() else { return }
        appRules[id] = rule == .automatic ? nil : rule
        extraGames = Set(appRules.filter { $0.value == .rest }.keys)
        AppRule.save(appRules, to: PetRuntime.defaults, legacyGames: extraGames)
        refreshActivity()
    }

    @objc func selectGame() {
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
                held = nil; dragged = false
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

    // A pass-through change can arrive between mouse-down and mouse-up.
    // Withdraw every interactive surface before returning to the event loop.
    private func refreshPointerControls() {
        guard let panel else { return }
        if passThrough {
            cancelAllInteraction()
            setHoverBar(visible: false, animated: false)
        }
        updateHit(at: PetRuntime.cursor())
        closePanel?.ignoresMouseEvents = passThrough || !status.interactive || !panel.isVisible
        syncMenu()
    }

    func gamePID(_ pid: pid_t, window: CGWindowID?) -> Bool {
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

    func playCoverPID(_ pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        let path = app.bundleURL?.path ?? app.executableURL?.path ?? ""
        return GameShield.isPlayCoverApp(path: path)
    }

    @objc func applicationsChanged(_ note: Notification) {
        nextWindowCheck = 0
        if note.name == NSWorkspace.screensDidSleepNotification {
            if held != nil {
                held = nil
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
            gameCache = GameCache()
        } else if (note.name == NSWorkspace.didTerminateApplicationNotification || note.name == NSWorkspace.didLaunchApplicationNotification),
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            gameCache.invalidate(app.processIdentifier)
        }
        if note.name == NSWorkspace.activeSpaceDidChangeNotification {
            cancelAllInteraction()
            prepareDesktopChange()
        }
        // Only the finished scan may bring the panels to the front.
        refreshActivity()
    }

    var placement = DesktopPlacement()
    var desktopChangePending = false

    private func prepareDesktopChange() {
        guard shielded == false else { return }
        desktopChangePending = true
        closePanel.orderOut(nil)
        hideHoverChrome()
        // Keep AppKit's mouse capture when another display is connected.
        if !PetRuntime.screens().contains(where: { $0 == screen }) {
            held = nil
            dragged = false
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

    private enum ActivityScan { case idle, pending, superseded }
    private var activityScan = ActivityScan.idle
    // A manual reveal must survive the asynchronous window scan. Never replay
    // a previous "show" request against a newer hide while the scan is running.
    private var revealAfterScan = false
    private let windowScanQueue = DispatchQueue(label: "local.dereqina.pet3d.window-scan", qos: .utility)

    private func evaluateActivity(endingSnooze cancel: Bool, windowList: CFArray? = nil, usedPrefetch: Bool = false) {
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
                if hoyolabLinked { checkHoYoLABFull() }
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
            if activityScan != .idle {
                activityScan = .superseded
                return
            }
            activityScan = .pending
            let scannedPID = frontApp?.processIdentifier
            let scan = PetRuntime.activityWindows
            windowScanQueue.async { [weak self] in
                let list = scan()
                DispatchQueue.main.async {
                    guard let self else { return }
                    let superseded = self.activityScan == .superseded
                    self.activityScan = .idle
                    // Coalesce changes during the scan. Never combine old windows
                    // with a new foreground app, Space or display layout.
                    if superseded || scannedPID != PetRuntime.frontApp()?.processIdentifier {
                        self.refreshActivity()
                        return
                    }
                    self.evaluateActivity(endingSnooze: false, windowList: list, usedPrefetch: true)
                }
            }
            return
        }
        // Only the explicitly quiet foreground app opts out of automatic
        // full-screen routing. Other games still block their own displays.
        let quietPID = ruleQuiet ? frontApp?.processIdentifier : nil
        let front = ruleQuiet ? nil : frontApp?.processIdentifier
        let screens = PetRuntime.screens()
        let list = usedPrefetch ? windowList : PetRuntime.activityWindows()
        guard let list, let top = screens.first?.frame.maxY else { applyProtection(true, now: now); return }
        let displays = screens.map { CGRect(x: $0.frame.minX, y: top - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        let frontIsSystem = frontApp?.bundleIdentifier.map { GameShield.systemOwners.contains($0.lowercased()) } ?? true
        let ownPID = getpid()
        var classified = [pid_t: Bool]()
        func isGame(_ pid: pid_t, window: CGWindowID?) -> Bool {
            if pid == quietPID { return false }
            if let c = classified[pid] { return c }
            let a = gamePID(pid, window: window); classified[pid] = a; return a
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
        let fits = screens.map { display in
            let size = display == screen ? panelSize : PetSizes.size(rememberedWidth(display))
            return allowed(display) && display.visibleFrame.width >= max(size.width,closePanel.frame.width)+24 &&
                display.visibleFrame.height >= size.height+closePanel.frame.height+24
        }
        let preferred = screens.firstIndex { $0 == screen }
        let route = playSession.destination(front: front, activeGame: activeGame, windows: windows,
            displays: displays, fits: fits, preferred: preferred, now: now,
            avoidFullscreen: avoidFullscreen, quietPID: quietPID)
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
            held = nil; dragged = false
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

    // MARK: - Drag, Drop, Stroke & Click Interaction

    func applicationDidResignActive(_ notification: Notification) {
        cancelAllInteraction()
    }

    private func cancelAllInteraction() {
        cancelTap()
        queuedAction = nil
        let now = PetRuntime.uptime()
        interaction.finish(at:now)
        if held != nil {
            held = nil
            view.dragTiltDeg = 0
            if dragged { dragged = false; dropToFloor(now:now) }
        }
    }

    private func cancelTap() {
        patAt = nil
        pendingTap = nil
        candidate = nil
        singleTap?.invalidate()
        singleTap = nil
    }

    private func confirmTap() {
        guard let zone = pendingTap else { return }
        cancelTap()
        guard status.interactive, held == nil, !passThrough, !menuOpen else { return }
        if canRespond { social.contact(PetRuntime.uptime()) }
        if seat != nil {
            if state == .perched && canRespond && pack.hasPoses { seatedReply(zone) }
        } else {
            triggerAction(zone.reply)
        }
    }

    private func tap(_ count: Int, zone: PetTouch) {
        if count == 2 {
            if pack.stretchEnabled {
                triggerAction("stretch")
                respond("✦",.systemOrange)
            }
            return
        }
        switch zone {
        case .head: respond("♥",.systemPink)
        case .leftShoe,.rightShoe: respond("!",.systemOrange)
        case .shoulder: respond("✦",.systemTeal)
        case .coat: respond("♪",.systemPink)
        }
        if seat != nil { standAt = max(standAt,PetRuntime.uptime()+6) }
        pendingTap = zone
        let timer = Timer(timeInterval:NSEvent.doubleClickInterval,repeats:false) { [weak self] _ in
            self?.confirmTap()
        }
        singleTap = timer
        RunLoop.main.add(timer,forMode:.common)
    }

    func grab(_ point: CGPoint, clicks: Int? = nil) {
        guard status.interactive, !passThrough else { return }
        cancelPendingTurn()
        let f=panel.frame
        let grabbedZone = PetTouch.zone(x:(point.x-f.minX)/f.width,y:(point.y-f.minY)/f.height,seated:seat != nil)
        let now = PetRuntime.uptime()
        let zone: PetTouch = canRespond && pack.hasPoses ? grabbedZone : .coat
        let matching = pendingTap == zone && (clicks == nil || clicks == 2)
        if !matching { confirmTap() }
        cancelTap()
        curiosity.reset(5)
        motionResponse=FollowThrough()
        social.rest()
        if canRespond && pack.hasPoses { pack.prefetch("wriggle") }
        view.emote = nil
        clearPreview()
        if hop != nil { dropToFloor(now: PetRuntime.uptime()) }
        // AppKit can round a fractional model origin. Scale the offset from the
        // actual frame under the pointer, or a size change magnifies that error.
        candidate = ClickCandidate(zone: zone, pressed: now, matchingSecond: matching)
        held = CGPoint(x: point.x - f.minX, y: point.y - f.minY)
        hop = nil
        interaction.begin()
        dragMotion.begin(point,at:PetRuntime.uptime())
        grabStart = point; lastPointer = point; dragged = false; velocity = .zero
        _ = handleStroke(at: point, now: now)
    }

    func pointerOverHead(_ point: CGPoint) -> Bool {
        let f = panel.frame
        guard f.width > 0, f.height > 0 else { return false }
        let ny = (point.y - f.minY) / f.height
        if seat != nil { return ny >= 0.54 && ny <= 0.84 }
        return ny >= 0.74 && ny <= 0.995
    }

    func drag(_ point: CGPoint) {
        guard var offset = held, !interaction.wonStroke else { return }
        if !dragged {
            let head = strokesEnabled && !quiet && !reduceMotionEnabled && canRespond &&
                candidate?.zone == .head && pointerOverHead(point) && canPatHead()
            guard interaction.startsDrag(dx:point.x-grabStart.x, dy:point.y-grabStart.y,
                                         width:panel.frame.width, allowHead:head) else {
                lastPointer = point
                _ = handleStroke(at:point, now:PetRuntime.uptime())
                return
            }
            cancelTap()
            interaction.interrupt()
            // Abandon support and landing physics without changing the visible grab pose.
            drop = nil
            hop = nil
            releaseBridge = nil
            squash = LandingSquash()
            view.squashX = 1
            view.squashY = 1
            view.endBlend()
            if state == .rising || inDescent || state == .perched || state == .sitDown {
                state = .idle
                activeClipID = "idle"
                clipTime = 0
                phaseOffset = 0
            }
            pack.prefetch("rise")
            if pack.hasPoses && canRespond && !effectiveLowPower {pack.prefetch("wind")}
            liftTime = PetRuntime.uptime()
        }
        let now = PetRuntime.uptime()
        lastPointer = point
        dragMotion.sample(point,at:now)
        let leftSeat = seat != nil
        if !dragged { view.invalidateFrame() }
        dragged = true; visit = nil; seat = nil; queuedAction = nil; invalidSeatSince = nil
        approaching=nil
        if leftSeat { syncMenu() }
        if let next = PetRuntime.screens().first(where: { $0.frame.contains(point) }), allowed(next), screen != next {
            followDisplay(next)
            dragMotion.begin(point,at:now)
            motionResponse=FollowThrough()
            let oldSize = panelSize
            adoptWidth(rememberedWidth(next))
            let scaled = Polish.rescaleGrab(.init(x: offset.x, y: offset.y,
                                                  panelW: oldSize.width, panelH: oldSize.height),
                                            newW: panelSize.width, newH: panelSize.height)
            offset = CGPoint(x: scaled.x, y: scaled.y)
            held = offset
        }
        guard let rect = screen?.visibleFrame else { return }
        let sz = panelSize
        position = CGPoint(
            x: min(max(rect.minX, rect.maxX - sz.width), max(rect.minX, point.x - offset.x)),
            y: min(max(rect.minY, rect.maxY - sz.height), max(rect.minY, point.y - offset.y))
        )
        let origin = screen.map { alignedOrigin(position,on:$0) } ?? position
        if panel.frame.size != sz { panel.setFrame(NSRect(origin:origin,size:sz),display:true) }
        else { panel.setFrameOrigin(origin) }
        updateHeldPose(now:now)
    }

    private func updateHeldPose(now: Double) {
        updatePreview(now: now, pointer: lastPointer)
        if reduceMotionEnabled {
            sway = DragSway()
            view.dragTiltDeg = 0
            return
        }
        // The hand keeps its original offset. Moving limbs never change the
        // capture radius, the preview position or the release impulse.
        let t = now-liftTime-0.12
        let v=dragMotion.velocity(at:now)
        let level=effectiveLowPower ? nil : motionResponse.sample(v,time:now,scale:panel.frame.width/144)
        if t >= 0 && canRespond && pack.hasPoses {
            let name=level == nil ? "wriggle":"wind"
            let c = pack.clip(name)
            if c.spec.id == name {
                let f = min(t,2.4) + max(0,t-2.4)*0.36
                let index = (level ?? 0)*24 + Int(f*c.spec.fps)%24
                if !["wind","wriggle"].contains(view.sample?.clip.spec.id ?? "") {
                    view.previousSample = view.sample
                    view.prevImage = view.currentImage
                    view.prevFlipX = view.flipX
                }
                view.setFrameSample(DisplaySample(clip:c,index:index,flipped:false))
                if t < 0.12 { view.crossfadeAlpha = CGFloat(t/0.12) }
                else { view.endBlend() }
            }
        }
        let speed = v.dx
        let clearance = screen.map { position.y - floorOrigin(in:$0.visibleFrame) } ?? 0
        let freedom = min(1,max(0,clearance/32))
        sway.advance(vx: Double(speed), dt: 1.0/30.0, held: true, freedom: perch.preview == nil ? Double(freedom) : 0)
        view.dragTiltDeg = CGFloat(sway.angle)
        _ = inactivity.observe(now: now, userMoved: true)
        life.noteInteraction()
    }

    func release(clicks: Int, at point: CGPoint) {
        guard held != nil else { return }
        let shown = perch.preview
        if point != lastPointer { drag(point) }
        let consumed = interaction.wonStroke || interaction.moved
        held = nil
        let now = PetRuntime.uptime()
        interaction.finish(at:now)
        previousTime = now
        if dragged, tryPerch(at:sitPoint,shown:shown,pointer:point) {
            respond("♪",.systemTeal)
            dragged = false
            saveRecent()
            return
        }
        if dragged {
            dragged = false
            let impulse = dragMotion.release(at:now)
            dropToFloor(now:now,cause:.release,downward:impulse.dy,horizontal:impulse.dx)
            saveRecent(at:drop.map { $0.horizontal(at:$0.contactTime) })
            return
        }
        defer { candidate = nil }
        guard !consumed, !inDescent, state != .rising, let candidate,
              let count = candidate.count(reported:clicks, released:now, interval:NSEvent.doubleClickInterval)
        else { return }
        tap(count,zone:candidate.zone)
    }

    private func cancelPendingTurn() {
        deferredWalk = nil
        turnWait = 0
    }

    func clearTravel() {
        cancelPendingTurn()
        approaching=nil;curiosity.reset()
        interaction.begin()
        cancelTap()
        walkGoal = nil
        drop = nil
        seat = nil; visit = nil; hop = nil
        invalidSeatSince = nil; trackedWindow = .zero
        mouseWasDown = false; nextWindowCheck = 0; standAt = 0
        velocity = .zero
    }

    func dropToFloor(now:Double, cause:DropCause = .interrupted, downward:Double = 0, horizontal:CGFloat = 0) {
        let sample = view.blend < 0.5 ? view.previousSample : view.sample
        clearTravel()
        nextVisitAt = now + PetRuntime.random(35...70)
        guard let area = screen?.visibleFrame else { restoreLastPlacement(); return }
        position.x = max(area.minX, min(position.x, area.maxX - panel.frame.width))
        if freeRoamDesktop {
            position.y = max(floorOrigin(in:area), min(position.y, area.maxY - panel.frame.height))
            finishLanding(in:area,now:now,keepY:true)
            syncMenu()
            return
        }
        let height = position.y - floorOrigin(in:area)
        // A tiny release at floor level should not restart a crouch.
        if height <= Polish.lowDropHeight {
            finishLanding(in:area,now:now)
            syncMenu()
            return
        }
        var start = 31.0
        if let sample {
            let progress = Double(sample.index)/Double(max(1,sample.clip.spec.frames-1))
            switch sample.clip.spec.id {
            case "perch","swing","seatpat": start = 0
            case "rise": start = progress*35
            case "sit": start = (1-progress)*35
            default: break
            }
        }
        let plan = DropPlan(cause:cause,height:height,scale:Double(panel.frame.width) / 144,
                            downward:downward,start:start,x:position.x,horizontal:horizontal,
                            bounds:area.minX...max(area.minX,area.maxX-panel.frame.width))
        drop = plan
        facingLeft = false
        let rise = pack.clip("rise")
        // A failed optional decode must not recurse through enterState.
        let valid = rise.spec.id == "rise" && rise.spec.frames >= 12
        enterState(.falling,clip:valid ? "rise" : "idle",now:now,
                   firstFrame:valid ? plan.index(at:0,frames:rise.spec.frames) : 0)
        crossfadeDuration = min(0.085,crossfadeDuration)
        previousTime = PetRuntime.uptime()
        syncMenu()
    }

    private func advanceDrop(in area:CGRect, now:Double) {
        guard let plan = drop else { finishLanding(in:area,now:now); return }
        if state == .falling {
            position.x = plan.horizontal(at:clipTime)
            position.y = floorOrigin(in:area) + plan.remaining(at:clipTime)
            panel.setFrameOrigin(screen.map { alignedOrigin(position,on:$0) } ?? position)
            if clipTime >= plan.contactTime {
                state = .landing
                let curve = Polish.landingCurve(height: Double(plan.height), impactSpeed: plan.topSpeed, scale: Double(panel.frame.width/144))
                squash.impact(fallSpeed: plan.topSpeed * max(0.15, curve.impact), scale: Double(panel.frame.width/144))
                view.endBlend()
                view.invalidateFrame()
            }
        }
        if clipTime >= plan.duration { finishLanding(in:area,now:now) }
    }

    func finishLanding(in area: CGRect, now: Double, keepY: Bool = false) {
        if !keepY { position.y = floorOrigin(in:area) }
        panel.setFrameOrigin(screen.map { alignedOrigin(position,on:$0) } ?? position)
        velocity = .zero
        drop = nil
        let pending = queuedAction
        queuedAction = nil; facingLeft = false
        stateTimeLeft = PetRuntime.random(1.5...3.5)
        if let pending { enterState(.action, clip: pending, now: now) }
        else { enterState(.idle, clip: "idle", now: now) }
    }

    func triggerAction(_ clipID: String, startAt:Int=0) {
        cancelPendingTurn()
        cancelTap()
        guard refuge == nil, shielded != true, clipID != "stretch" || pack.stretchEnabled else { return }
        let now = PetRuntime.uptime()
        social.rest()
        switch state.route(repeating: activeClipID == clipID, seated: seat != nil, hopping: hop != nil) {
        case .ignore:
            if view.emote == nil { respond("✦", .systemOrange) }
            return
        case .queue:
            if autonomousAction {
                let exit = CompanionTransitions.exit(activeClipID, frame:frameIndex, builtIn:pack.builtInPoses)
                if exit != .finish {
                    queuedAction = nil
                    enterState(.action, clip:clipID, now:now, firstFrame:startAt, interruption:exit)
                    return
                }
            }
            queuedAction = clipID
            syncMenu()
        case .brake:
            visit = nil
            queuedAction = clipID
            if state != .stopWalk { beginStopWalk(now: now) }
            else { syncMenu() }
        case .rise:
            beginRise(then: clipID)
        case .drop:
            queuedAction = clipID
            dropToFloor(now: now)
        case .play:
            visit = nil
            facingLeft = false
            enterState(.action, clip: clipID, now: now, firstFrame: startAt)
        }
    }

    func beginRise(then action: String?) {
        cancelTap()
        guard state != .rising else { if let action { queuedAction = action }; return }
        let now = PetRuntime.uptime()
        stayOnSill = false
        queuedAction = action; nextVisitAt = now + PetRuntime.random(35...70)
        // Continue tracking until the feet leave the window, including manual stand-up.
        enterState(.rising, clip: "rise", now: now)
        syncMenu()
    }

    // The start/walk/stop frames are rendered facing LEFT (camera angle -90), so mirror them only when facing right.
    static func walkFlip(facingLeft: Bool, clip: String) -> Bool {
        !facingLeft && (clip == "start" || clip == "walk" || clip == "stop")
    }

    // Ground speed matching the walk stride.
    // walk.vmd is a treadmill loop: the planted ankle slides back 0.19 MMD units per 1/30 s frame
    // (= 5.7 units/s). Measured on the exported 288 px frames, the planted boot moves ~6.75 px per
    // 15 fps frame => 6.75 / 2 px/pt * 15 = 50.6 pt/s at the 144 pt canonical size.
    var strideSpeed: CGFloat { 50.6 * panel.frame.width / 144.0 }

    // Forward treadmill distance (MMD units) authored in generate.py travel() for start/stop.
    static func gaitTravel(_ clip: String, _ frame: Double) -> Double {
        let v = 0.19
        if clip == "start" {
            let t = max(0, frame - 14)
            return v * (t <= 16 ? t * t / 32 : t - 8)
        }
        if clip == "stop" {
            let t = min(20, max(0, frame))
            return v * (t - t * t / 40)
        }
        return 0
    }

    // Move along the facing direction by the distance the planted foot travels during start/stop,
    // so the feet do not slide while the window stays still.
    func advanceGait(_ clip: String, in rect: CGRect) {
        let spec = (view.sample?.clip ?? pack.clip(clip)).spec
        let f = min(clipTime, Double(spec.frames) / spec.fps) * 30.0
        let d = Self.gaitTravel(clip, f) - Self.gaitTravel(clip, gaitClipTime)
        gaitClipTime = f
        guard d > 0 else { return }
        let ptPerUnit = strideSpeed / (0.19 * 30.0)
        var dx = CGFloat(d) * ptPerUnit * (facingLeft ? -1 : 1)
        if let goal = walkGoal {
            let remaining = goal-position.x
            dx = dx < 0 ? max(dx,min(0,remaining)) : min(dx,max(0,remaining))
        }
        position.x = min(max(rect.minX, rect.maxX - panel.frame.width), max(rect.minX, position.x + dx))
        panel.setFrameOrigin(screen.map { alignedOrigin(position, on: $0) } ?? position)
    }

    // MARK: - 3D Behavior State Machine & Tick

    func enterState(_ next: PetState, clip id: String, now: Double, firstFrame: Int = 0, autonomous: Bool = false, interruption: CompanionTransitions.Exit? = nil) {
        patAt = nil
        if next != .startWalk && next != .walk && next != .stopWalk { approaching=nil }
        if next != .falling && next != .landing { drop = nil }
        if next != .walk && next != .startWalk && next != .stopWalk { walkGoal = nil }
        if next != .hopping { hop = nil }
        let asset = playbackID(id)
        let c = pack.clip(asset)
        if c.spec.id != asset {
            if panel != nil && refuge == nil { dropToFloor(now: now) }
            else { enterState(.idle, clip: "idle", now: now) }
            return
        }
        // If interrupted, start from the dominant visible layer, not a barely
        // visible target. Only looping clips can change their entry phase.
        interaction.interrupt()
        let source = view.blend < 0.5 ? view.previousSample : view.sample
        let flip = !pack.hasPoses && Self.walkFlip(facingLeft: facingLeft, clip: id)
        var targetFrame = DisplaySample(clip:c, index:min(c.spec.frames-1,max(0,firstFrame)), flipped:flip)
        if let source {
            var change = targetFrame.difference(from: source, threshold: pack.manifest.alphaThreshold)
            // A manual interruption need not coincide with double support.
            // Find the closest part of the deceleration, including a partial turn.
            if pack.hasPoses && next == .stopWalk && firstFrame == 0 {
                let early = state == .startWalk && source.index < 8
                let indices = early ? 10...17 : 0...9
                var score = Double.infinity
                for i in indices {
                    let frame=DisplaySample(clip:c,index:i,flipped:false)
                    let cost=frame.difference(from:source,threshold:pack.manifest.alphaThreshold)
                    if cost < score { targetFrame=frame; score=cost }
                }
                change=score
            }
            if next == .idle && c.spec.loop && source.clip.spec.id != id {
                var best = targetFrame, score = change
                for i in stride(from:1,to:c.spec.frames,by:max(1,c.spec.frames/30)) {
                    let candidate=DisplaySample(clip:c,index:i,flipped:flip)
                    let d=candidate.difference(from:source,threshold:pack.manifest.alphaThreshold)
                    if d < score { score=d; best=candidate }
                }
                if score + 0.008 < change { targetFrame=best; change=score }
            }
            let gait = next == .walk || next == .stopWalk || next == .startWalk
            let patCut = pack.builtInPoses && (id == "seatpat" || source.clip.spec.id == "seatpat")
            let blend = !patCut && interruption != .direct && Polish.allowCrossfade(prevFlip: source.flipped, nextFlip: targetFrame.flipped,
                                              prevClip: source.clip.spec.id, nextClip: c.spec.id,
                                              instantImpact: next == .landing, reduceMotion: reduceMotionEnabled)
            crossfadeDuration = (!blend || next == .landing || reduceMotionEnabled) ? 0.001 : (gait ? 0.11 : min(0.16, max(0.10, change >= 0.32 ? 0.12 : 0.14)))
            if interruption == .briefBlend { crossfadeDuration = min(0.06, crossfadeDuration) }
            if blend {
                view.previousSample = source
                view.prevImage = source.clip.images[source.index]
                view.prevFlipX = source.flipped
                crossfadeElapsed = 0
                view.crossfadeAlpha = 0
            } else {
                view.endBlend()
                crossfadeElapsed = crossfadeDuration
            }
        } else {
            view.endBlend()
            crossfadeElapsed = crossfadeDuration
        }
        releaseBridge = nil
        if pack.hasPoses && ["wriggle","wind"].contains(source?.clip.spec.id ?? "") {
            if next == .sitDown { releaseBridge = "settle" }
            if next == .falling, let plan=drop, plan.cause == .release {
                let curve = Polish.landingCurve(height: Double(plan.height), impactSpeed: plan.topSpeed, scale: Double(panelSize.width)/144)
                if curve.flightBlend >= 0.55 { releaseBridge = "flight" }
            }
        }
        if releaseBridge != nil {
            view.endBlend()
        }
        state = next
        autonomousAction = next == .action && autonomous
        activeClipID = id
        clipTime = (next == .stopWalk || next == .action) ? Double(targetFrame.index)/c.spec.fps : 0
        gaitClipTime = clipTime*30
        phaseOffset = targetFrame.index
        frameIndex = phaseOffset
        pack.setActiveClip(asset)
        if let bridge=releaseBridge {
            let transition=pack.clip(bridge)
            if transition.spec.id==bridge { targetFrame=DisplaySample(clip:transition,index:0,flipped:false) }
        }
        view.setFrameSample(targetFrame)
        if timer != nil { scheduleTickTimer() }
        if statusItem != nil { syncMenu() }

        // Prefetch likely next clip asynchronously so transitions never hitch
        switch next {
        case .startWalk:
            pack.prefetch(playbackID("walk"))
            pack.prefetch(playbackID("stop"))
            pack.prefetch("idle")
        case .walk:      pack.prefetch(playbackID("stop"))
        case .sitDown:   pack.prefetch("perch")
        case .hopping:   pack.prefetch("sit")
        case .perched:
            if id=="perch" && canRespond && lifeEnabled && pack.hasPoses {pack.prefetch("swing")}
            else {pack.prefetch("rise")}
        case .stopWalk, .rising, .action: pack.prefetch("idle")
        case .idle, .falling, .landing: break
        }
    }

    var stopDistance: CGFloat { strideSpeed * 10/30 }
    var minimumWalk: CGFloat { strideSpeed * (26+10)/30 + 2 }

    func beginStopWalk(now: Double) {
        guard state == .startWalk || state == .walk else { return }
        if state == .startWalk {
            let spec = pack.clip(playbackID("start")).spec
            let f = min(clipTime, Double(spec.frames) / max(1, spec.fps)) * 30.0
            let t = max(0, f - 14)
            let fraction = t <= 0 ? 0.08 : (t <= 16 ? min(1, t / 16) : 1)
            walkSpeed = Double(strideSpeed) * fraction
        }
        // Select the deceleration phase before creating the display sample.
        // Rendering, hit testing and gait travel must start on the same frame.
        let fraction = min(1, max(0, walkSpeed / Double(strideSpeed)))
        var first = 0
        if fraction < 0.92 {
            let last = pack.clip(playbackID("stop")).spec.frames - 1
            first = Int(((1 - fraction) * Double(last)).rounded())
        }
        enterState(.stopWalk, clip: "stop", now: now, firstFrame: first)
    }

    func planWalk(to x:CGFloat, in area:CGRect, now:Double) -> Bool {
        let right = max(area.minX,area.maxX-panel.frame.width)
        let goal = min(right,max(area.minX,x))
        let delta = goal-position.x
        guard abs(delta) >= minimumWalk else { return false }
        let wantLeft = delta < 0
        if walking && wantLeft != facingLeft {
            pendingWalkLeft = wantLeft
            deferredWalk = goal
            turnWait = 0.22
            if state != .stopWalk { beginStopWalk(now: now) }
            return true
        }
        if wantLeft != facingLeft && turnWait <= 0 && deferredWalk == nil {
            pendingWalkLeft = wantLeft
            deferredWalk = goal
            turnWait = 0.22
            return true
        }
        facingLeft = wantLeft
        turnGate.snap(facingLeft)
        deferredWalk = nil
        turnWait = 0
        walkSpeed = 0
        midWalkPaused = false
        let stride = strideSpeed*0.6
        let edges = facingLeft ? position.x-area.minX : right-position.x
        let fixed = strideSpeed*36/30
        let count = Int(max(0,((abs(delta)-fixed)/stride).rounded()))
        walkCycles = min(count,Int(max(0,((edges-fixed)/stride).rounded(.down))))
        let sign:CGFloat=facingLeft ? -1 : 1
        walkGoal = position.x + sign*(fixed+stride*CGFloat(walkCycles))
        walkElapsed=0
        walkSpan=stride*CGFloat(walkCycles)
        walkOrigin=position.x+sign*strideSpeed*26/30
        // The 15 fps walk loop was authored at this speed.
        enterState(.startWalk,clip:"start",now:now)
        return true
    }

    func chooseTarget(in rect: CGRect) {
        let reach = min(rect.width*0.6,strideSpeed*CGFloat(PetRuntime.random(3.0...7.0)))
        let left = position.x-rect.minX
        let right = rect.maxX-panel.frame.width-position.x
        let directions = [(-1.0,left),(1.0,right)].filter { $0.1 >= minimumWalk }
        guard !directions.isEmpty else { stateTimeLeft = 5; return }
        let direction = directions[PetRuntime.randomIndex(directions.count)]
        let length = CGFloat(PetRuntime.random(minimumWalk...max(minimumWalk,min(reach,direction.1))))
        if !planWalk(to:position.x+direction.0*length,in:rect,now:PetRuntime.uptime()) {
            stateTimeLeft = 3
        }
    }

    func visitTarget(in area:CGRect) -> CGPoint? {
        guard let planned = visit, let hit = sill(at:planned.point),
              hit.id == planned.id, abs(hit.box.maxY-planned.point.y) < 3 else { return nil }
        let box = hit.box, x = hit.x
        let origin = CGPoint(x:x-panel.frame.width*CGFloat(pack.manifest.sitXFrac),
                             y:box.maxY-panel.frame.height*CGFloat(pack.manifest.seatYFrac))
        let rise = origin.y-floorOrigin(in:area)
        guard origin.x >= area.minX, origin.x+panel.frame.width <= area.maxX,
              origin.y+panel.frame.height <= area.maxY,
              rise >= 0, rise <= 2.0*panel.frame.height else { return nil }
        return origin
    }

    func startVisit(_ planned:(CGWindowID,CGPoint), in area:CGRect, now:Double) {
        visit = planned
        guard let goal = visitTarget(in:area) else { visit = nil; return }
        if !planWalk(to:goal.x,in:area,now:now) { launch(in:area,now:now) }
    }

    private func launch(in area:CGRect, now:Double) {
        guard let goal = visitTarget(in:area), abs(goal.x-position.x) <= minimumWalk+3,
              let planned = visit else { rest(now); return }
        if goal.y-position.y <= 4 && abs(goal.x-position.x)<4 {
            if !tryPerch(at:planned.point,expected:planned.id) { rest(now) }
            return
        }
        let rise = pack.clip("rise")
        guard rise.spec.id == "rise" else { rest(now); return }
        facingLeft = false
        checkedLaunch = false
        checkedCrest = false
        let path = SillHop(from:position,to:goal,scale:panel.frame.width/144,
                           ceiling:area.maxY-panel.frame.height)
        hop = path
        enterState(.hopping,clip:"rise",now:now,firstFrame:path.index(0,frames:rise.spec.frames))
    }

    private func rest(_ now:Double) {
        visit = nil
        facingLeft = false
        walkSpeed = 0
        enterState(.idle,clip:"idle",now:now)
        stateTimeLeft = PetRuntime.random(2.5...5.0)
    }

    private func advanceHop(in area:CGRect, now:Double) {
        guard let path = hop, let planned = visit else { dropToFloor(now:now); return }
        let leaving = !checkedLaunch && clipTime >= path.prepare
        let crest = !checkedCrest && clipTime >= path.prepare + path.flight*0.65
        if leaving || crest {
            guard let end = visitTarget(in:area), hypot(end.x-path.to.x,end.y-path.to.y)<3 else {
                if leaving { rest(now) }
                else { dropToFloor(now:now,cause:.lostSupport) }
                return
            }
            if leaving { checkedLaunch = true }
            if crest { checkedCrest = true }
        }
        position = path.point(clipTime)
        panel.setFrameOrigin(position)
        if clipTime >= path.duration {
            guard visitTarget(in:area) != nil, tryPerch(at:planned.point,expected:planned.id) else {
                dropToFloor(now:now,cause:.lostSupport)
                return
            }
        }
    }

    func canPatHead() -> Bool {
        guard queuedAction == nil, singleTap == nil, patAt == nil, !menuOpen,
              !dragged, held != nil || PetRuntime.buttons() == 0 else { return false }
        if (state == .idle || autonomousAction) && seat == nil { return true }
        return seat != nil && activeClipID != "seatpat" && (state == .perched || state == .sitDown)
    }

    func handleStroke(at cursor: CGPoint, now:Double) -> Bool {
        let pressed = held != nil
        guard strokesEnabled, !quiet, !reduceMotionEnabled, canRespond, canPatHead(),
              pressed || !effectiveLowPower, view.prevImage == nil, panel.frame.contains(cursor) else {
            interaction.interrupt()
            return false
        }
        let local = view.convert(panel.convertPoint(fromScreen:cursor),from:nil)
        let w=view.bounds.width, h=view.bounds.height
        guard w > 0, h > 0, view.visibleAlpha(at:local)*255 > CGFloat(pack.manifest.alphaThreshold) else {
            interaction.interrupt()
            return false
        }
        guard let result = interaction.sample(x:local.x/w, y:local.y/h, seated:seat != nil, now:now,
                                              pressed:pressed, lowPower:effectiveLowPower, speed:lastCursorSpeed)
        else { return false }
        candidate = nil
        social.contact(now)
        let reply: String
        switch result {
        case .head(let response):
            reply = pack.hasPoses && social.contacts >= 3 &&
                (response == "look" || (social.contacts == 8 && response == "drowsy")) ? "nuzzle" : response
        case .body(let response):
            reply = response
            _ = inactivity.observe(now:now, userMoved:true)
            life.noteInteraction()
            life.remember(reply)
        }
        if seat != nil {
            if pack.hasPoses { seatedReply(.head) }
            respond("♥",.systemPink)
            return true
        }
        triggerAction(reply)
        switch reply {
        case "nuzzle","look": respond("♥",.systemPink)
        case "greeting": respond("♪",.systemPink)
        case "tuck": respond("✦",.systemOrange)
        default: respond("zZ",.systemIndigo)
        }
        return true
    }

    func handleWelcome(at cursor: CGPoint, now: Double) -> Bool {
        let moved = lastUserCursor.map { hypot(cursor.x - $0.x, cursor.y - $0.y) > 2.5 } ?? false
        lastUserCursor = cursor
        let welcome = inactivity.observe(now: now, userMoved: moved || PetRuntime.buttons() != 0)
        guard welcome, canAutonomous else { return false }
        guard state == .idle, seat == nil, refuge == nil else { return false }
        let reply = social.contacts >= 3 && pack.hasPoses ? "greeting" : "look"
        life.remember(reply)
        life.noteInteraction()
        enterState(.action, clip: reply, now: now, autonomous:true)
        respond(social.contacts >= 3 ? "♥" : "♪", .systemPink)
        return true
    }

    func nextLifeAction() -> String {
        let nowDate = PetRuntime.now()
        let comps = PetRuntime.calendar().dateComponents([.year, .month, .day, .hour], from: nowDate)
        let hour = comps.hour ?? 12

        // Morning (06:00-10:59): greet once on first morning appearance of the day.
        if (6...10).contains(hour) {
            let dayKey = String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
            if PetRuntime.defaults.string(forKey: "pet.lastMorningGreetDay") != dayKey {
                PetRuntime.defaults.set(dayKey, forKey: "pet.lastMorningGreetDay")
                life.remember("greeting")
                return "greeting"
            }
        }

        return life.pick(rnd01: PetRuntime.random(0...1), hour: hour, contacts: social.contacts,
                             stretch: pack.stretchEnabled, poses: pack.hasPoses, idleAway: social.away)
    }

    private func isProtectedTitlebar(_ point: CGPoint) -> Bool {
        seat != nil && Safety.titlebarStrip(trackedWindow).contains(point)
    }

    // Use the same geometry on movement, on press and at the end of each animation tick.
    func acceptsPointer(at cursor: CGPoint) -> Bool {
        guard status.interactive, !passThrough, panel.frame.contains(cursor) else { return false }
        if isProtectedTitlebar(cursor) { return false }
        let point = view.convert(panel.convertPoint(fromScreen: cursor), from: nil)
        return view.visibleAlpha(at: point) * 255 > CGFloat(pack.manifest.alphaThreshold)
    }

    @discardableResult
    func updateHit(at cursor: CGPoint) -> Bool {
        // A button already held outside the pet must not acquire a new drag target.
        let externalDrag = held == nil && PetRuntime.buttons() != 0
        let hit = !externalDrag && acceptsPointer(at: cursor)
        let ignore = !status.interactive || passThrough || (held == nil && !menuOpen && !hit)
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
        return hit
    }

    @objc func tick() {
        guard shielded == false, !desktopChangePending else { return }
        let now = PetRuntime.uptime()
        // The 8 Hz power-saving timer normally advances by 125 ms. Use the
        // real clock for playback, protect motion from long stalls and wake.
        let elapsed = max(0, now - previousTime)
        let dt = elapsed > 0.5 ? 0 : Polish.clampFrameDt(elapsed)
        previousTime = now
        life.tick(dt)
        squash.advance(dt)
        if held == nil { sway.advance(vx: 0, dt: dt, held: false, freedom: reduceMotionEnabled ? 0 : 1) }
        view.squashX = CGFloat(squash.scaleX)
        view.squashY = CGFloat(squash.scaleY)
        view.dragTiltDeg = CGFloat(sway.angle)
        if let area = screen?.visibleFrame {
            let clearance = max(0, position.y - floorOrigin(in: area))
            let pose = contactShadowPose(clearance: Double(clearance), panelH: Double(panel.frame.height),
                                         motion: walkSpeed, squashY: squash.scaleY,
                                         seated: seat != nil || refuge != nil)
            view.shadowWidthScale = CGFloat(pose.width)
            view.shadowHeightScale = CGFloat(pose.height)
        }
        if deferredWalk != nil && (!exploring || held != nil || menuOpen) {
            cancelPendingTurn()
        }
        if let goal = deferredWalk, turnWait > 0, state == .idle {
            turnWait -= dt
            if turnWait <= 0, let area = screen?.visibleFrame {
                deferredWalk = nil
                facingLeft = pendingWalkLeft
                turnGate.snap(facingLeft)
                _ = planWalk(to: goal, in: area, now: now)
            }
        }

        if menuOpen { curiosity.reset(1); setHoverBar(visible: false); return }
        if elapsed > 0.5 { resetSeatObservation(); curiosity.reset(1) }
        if held != nil && !interaction.wonStroke {
            if dragged { updateHeldPose(now:now) }
            else { _ = handleStroke(at:lastPointer, now:now) }
            setHoverBar(visible: false)
            return
        }
        if walking && !exploring {
            // Finish the stride without launching a pending window visit.
            approaching = nil
            visit = nil
            beginStopWalk(now: now)
        }
        if deferredSize != nil && !sizeBusy { flushSize() }
        let (clip, finished) = advancePlayback(dt: dt)
        let cursor = PetRuntime.cursor()
        displayFrame(clip: clip, cursor: cursor, dt: dt)
        // Resolve the click target after seat tracking, gravity or a state change.
        defer {
            updateHit(at: cursor)
            updateHoverChrome(cursor: cursor, now: now)
            if timer != nil { scheduleTickTimer() }
        }

        if refuge != nil { return }
        if held == nil && handleCursor(cursor, now: now, dt: dt) { return }
        guard let rect = screen?.visibleFrame else { return }
        advanceState(in: rect, now: now, dt: dt, clip: clip, finished: finished)
    }

    private func advancePlayback(dt: Double) -> (LoadedClip, Bool) {
        let clip: LoadedClip
        let asset=playbackID(activeClipID)
        if let shown = view.sample, shown.clip.spec.id == asset { clip = shown.clip }
        else { clip = pack.clip(asset) }
        if inDescent || hop != nil { clipTime += min(dt,0.05) }
        else if state == .walk { clipTime += dt * stridePlaybackRate(horizontalSpeed: walkSpeed, cruiseSpeed: Double(strideSpeed)) }
        else { clipTime += dt }
        let finished: Bool
        if let hop, state == .hopping {
            frameIndex = hop.index(clipTime,frames:clip.spec.frames)
            finished = false
        } else if let drop, inDescent && activeClipID == "rise" {
            frameIndex = drop.index(at:clipTime,frames:clip.spec.frames)
            finished = false
        } else {
            (frameIndex, finished) = CompanionSchedule.sample(
                clip.spec, time: clipTime, phase: phaseOffset,
                stretchLimit: activeClipID == "stretch" ? pack.stretchLimit : nil
            )
        }
        if view.prevImage != nil {
            crossfadeElapsed += dt
            if crossfadeElapsed >= crossfadeDuration {
                view.endBlend()
            } else {
                let u = crossfadeElapsed / crossfadeDuration
                view.crossfadeAlpha = CGFloat(u*u*(3-2*u))
            }
        }
        if held == nil { view.dragTiltDeg = CGFloat(sway.angle) }
        return (clip, finished)
    }

    private func displayFrame(clip: LoadedClip, cursor: CGPoint, dt: Double) {
        var sample = DisplaySample(clip:clip,index:frameIndex,flipped:!pack.hasPoses && Self.walkFlip(facingLeft:facingLeft,clip:activeClipID))
        if let bridge=releaseBridge {
            let progress = bridge=="settle" ? clipTime*15/9 : clipTime/max(0.01,drop?.contactTime ?? 0)
            if progress < 1 {
                let c=pack.clip(bridge)
                if c.spec.id==bridge {
                    sample=DisplaySample(clip:c,index:min(c.spec.frames-1,Int(progress*Double(c.spec.frames))),flipped:false)
                }
            } else { releaseBridge=nil }
        }
        if state != .idle || quiet || !canRespond { gazeReference=nil; social.gazeX=0; social.gazeY=0 }
        if let lastUserCursor {
            lastCursorSpeed = hypot(cursor.x - lastUserCursor.x, cursor.y - lastUserCursor.y) / max(0.008, dt)
        }
        if singleTap == nil && state == .idle && !quiet && canRespond && pack.hasPoses && view.prevImage == nil && !effectiveLowPower && !reduceMotionEnabled {
            let box = panel.frame
            let dx = cursor.x-box.midX, dy = cursor.y-(box.minY+box.height*0.87)
            let range = box.width * (social.contacts >= 3 ? 2.2 : 1.65)
            let near = hypot(dx,dy) <= range
            let moved = lastUserCursor.map { hypot(cursor.x-$0.x, cursor.y-$0.y) > 2 } ?? false
            let side = gazeGate.observe(Double(dx / max(1, box.width)))
            let follow = glance.allowFollow(near: near, cursorMoved: moved, dt: dt) && side != 0
            if near || abs(social.gazeX)+abs(social.gazeY)>0.08 {
                if near { pack.prefetch("breath") }
                if near && (gazeReference.map { hypot(cursor.x-$0.x,cursor.y-$0.y)>2 } ?? true) {
                    social.watching=0
                    gazeReference=cursor
                }
                social.watching += dt
                if follow || abs(social.gazeX)+abs(social.gazeY)>0.08 {
                    let index = social.lookIndex(dx:follow ? dx/(box.width*0.85) : 0,dy:follow ? dy/box.width : 0,dt:dt,phase:clipTime)
                    // The same 45 head directions have two additional breathing poses.
                    let breath = 1-cos(clipTime*2*Double.pi/3.35)
                    let inhale = index<45 && breath>=0.5
                    let name = inhale ? "breath" : "gaze"
                    let pose = inhale && breath>1.5 ? index+45 : index
                    let gaze = pack.clip(name)
                    if gaze.spec.id == name { sample = DisplaySample(clip:gaze,index:pose,flipped:false) }
                }
            } else { gazeReference=nil; social.watching=0 }
            // Keep clipTime so leaving gaze does not restart idle breathing.
        }
        view.setFrameSample(sample)
        cursorNearby = panel.frame.insetBy(dx:-24,dy:-24).contains(cursor)
        if var e = view.emote {
            e.age += dt
            view.emote = e.age < e.duration ? e : nil
        }
    }

    // A gesture or approach that consumed the tick must finish before autonomous behavior.
    private func handleCursor(_ cursor: CGPoint, now: Double, dt: Double) -> Bool {
        if let area=screen?.visibleFrame {
            let allowed=exploring && Polish.approachAllowed(enabled: approachCursor, buttonsDown: PetRuntime.buttons() != 0, draggingExternal: PetRuntime.buttons() != 0, cursorSpeed: lastCursorSpeed)
            if let aim=approaching {
                let moved=hypot(cursor.x-aim.x,cursor.y-aim.y)>panel.frame.width*0.72
                if !allowed || moved || abs(cursor.x-panel.frame.midX)<panel.frame.width*0.87 {
                    approaching=nil
                    cancelPendingTurn()
                    if state == .startWalk || state == .walk { beginStopWalk(now: now); return true }
                }
            }
            if curiosity.observe(cursor,frame:panel.frame,area:area,dt:dt,
                  eligible:allowed && state == .idle && seat == nil && singleTap==nil && social.stage<2 && !interaction.awaitingReturn(at:now)) != nil {
                approaching=cursor
                let stop = Polish.approachStopX(cursorX: Double(cursor.x), panelMidX: Double(panel.frame.midX),
                                                panelW: Double(panel.frame.width), areaMin: Double(area.minX), areaMax: Double(area.maxX))
                if planWalk(to: CGFloat(stop), in:area, now:now) {
                    social.rest()
                    nextVisitAt=max(nextVisitAt,now+12)
                    return true
                }
                approaching=nil
            }
        }
        if handleWelcome(at: cursor, now: now) { return true }
        if handleStroke(at:cursor,now:now) { return true }
        if canAutonomous {
            social.away += dt
            let moving = social.lastCursor.map { hypot(cursor.x-$0.x,cursor.y-$0.y) > 2 } ?? false
            social.lastCursor = cursor
            if moving && cursorNearby {
                let returning = social.stage >= 2
                social.rest()
                if returning && queuedAction == nil && singleTap == nil && !interaction.awaitingReturn(at:now)
                    && (state == .idle || (state == .action && activeClipID == "drowsy")) {
                    let reply = social.contacts >= 8 && pack.hasPoses ? "nuzzle" : (social.contacts >= 3 ? "greeting" : "look")
                    enterState(.action,clip:reply,now:now, autonomous:true)
                    respond(social.contacts >= 3 ? "♥" : "♪",.systemPink)
                    return true
                }
            }
        } else { social.rest(); social.lastCursor=nil }
        return false
    }

    private func advanceState(in rect: CGRect, now: Double, dt: Double, clip: LoadedClip, finished: Bool) {
        switch state {
        case .hopping:
            advanceHop(in:rect,now:now)

        case .falling, .landing:
            advanceDrop(in:rect,now:now)

        case .sitDown:
            if !trackSeat(now: now) { return }
            if finished { enterState(.perched, clip: "perch", now: now) }

        case .perched:
            if !trackSeat(now: now) { return }
            guard invalidSeatSince == nil else {return}
            if activeClipID=="swing" || activeClipID=="seatpat" {
                if finished || clipTime >= clip.spec.duration || !canRespond {
                    let complete = canRespond && (finished || clipTime >= clip.spec.duration)
                    if complete { perch.nextSwing = PetRuntime.random(5.5...11) }
                    let phase = CompanionTransitions.perchPhase(
                        completedPat: complete && activeClipID == "seatpat",
                        builtIn: pack.builtInPoses, frames: pack.clip("perch").spec.frames)
                    enterState(.perched, clip:"perch", now:now, firstFrame:phase)
                }
                return
            }
            if singleTap != nil { return }
            if let patAt {
                if !canRespond { self.patAt = nil }
                else if clipTime >= patAt { enterState(.perched,clip:"seatpat",now:now) }
                return
            }
            if exploring && !stayOnSill && now >= standAt { beginRise(then: nil) }
            else if canAutonomous && pack.hasPoses && clipTime >= perch.nextSwing {
                enterState(.perched,clip:"swing",now:now)
            }

        case .rising:
            guard trackSeat(now: now) else { return }
            if invalidSeatSince == nil && (finished || frameIndex >= (clip.spec.frames-1)*31/35) {
                dropToFloor(now:now,cause:.departure)
            }

        case .action:
            if finished || (clip.spec.loop && clipTime >= clip.spec.duration) {
                if let request = queuedAction {
                    queuedAction = nil
                    enterState(.action,clip:request,now:now)
                } else {
                    enterState(.idle,clip:"idle",now:now)
                    stateTimeLeft = PetRuntime.random(2.0...4.5)
                    nextLifeAt=max(nextLifeAt,now+8)
                    nextVisitAt=max(nextVisitAt,now+3)
                }
            }

        case .startWalk:
            advanceGait("start", in: rect)
            let startSpec = clip.spec
            let startF = min(clipTime, startSpec.duration) * 30.0
            let startT = max(0, startF - 14)
            walkSpeed = Double(strideSpeed) * (startT <= 0 ? 0.08 : (startT <= 16 ? min(1, startT / 16) : 1))
            if finished {
                walkSpeed = Double(strideSpeed)
                if walkCycles==0 { beginStopWalk(now: now) }
                else { enterState(.walk,clip:"walk",now:now) }
            }

        case .stopWalk:
            advanceGait("stop", in:rect)
            if finished {
                if let request=queuedAction {
                    queuedAction=nil; facingLeft=false; visit=nil
                    enterState(.action,clip:request,now:now)
                } else if visit != nil { launch(in:rect,now:now) }
                else if midWalkPaused {
                    midWalkPaused = false
                    rest(now)
                    if canAutonomous {
                        enterState(.action, clip: PetRuntime.random(0...1) < 0.55 ? "look" : "tuck", now: now, autonomous:true)
                        respond("?", .systemTeal)
                    }
                }
                else {
                    let arrived = approaching != nil
                    rest(now)
                    if arrived {
                        // Give the existing gaze a full beat before wandering off.
                        social.rest()
                        stateTimeLeft=max(stateTimeLeft,4.4)
                        nextLifeAt=max(nextLifeAt,now+4.4)
                        nextVisitAt=max(nextVisitAt,now+8)
                    }
                    // A manual stop is a new placement. Save after the final
                    // stride and any queued width, without changing the bookmark.
                    if mode == .stay && !ruleQuiet {
                        flushSize()
                        saveRecent()
                    }
                }
            }

        case .walk:
            guard walkGoal != nil else {
                visit = nil
                beginStopWalk(now: now)
                return
            }
            let sign: CGFloat = facingLeft ? -1 : 1
            let travelTime=max(0.20, Double(walkCycles)*0.6)
            // Cruise after start; only brake for the screen edge. Goal arrival is
            // handled by the authored stop clip so speed stays continuous.
            let edgeRemain = facingLeft ? Double(position.x-rect.minX) : Double(rect.maxX-panel.frame.width-position.x)
            let factor=max(0.22, edgeApproachFactor(remainingToEdge: edgeRemain, panelW: Double(panel.frame.width)))
            walkSpeed = Double(strideSpeed) * factor
            walkElapsed=min(travelTime, walkElapsed + dt * factor)
            position.x=walkOrigin+sign*walkSpan*CGFloat(walkElapsed/max(0.001,travelTime))
            position.x=max(rect.minX,min(rect.maxX-panel.frame.width,position.x))
            panel.setFrameOrigin(screen.map { alignedOrigin(position, on: $0) } ?? position)
            if walkElapsed >= travelTime { beginStopWalk(now: now) }

        case .idle:
            advanceIdle(in: rect, now: now, dt: dt)
        }
    }

    private func advanceIdle(in rect: CGRect, now: Double, dt: Double) {
        if deferredWalk != nil || turnWait > 0 { return }
        if !canAutonomous || singleTap != nil || interaction.awaitingReturn(at:now) { return }
        if social.away >= 120 && social.stage < 2 {
            social.stage=2
            enterState(.action,clip:"drowsy",now:now, autonomous:true)
            respond("zZ",.systemIndigo)
            return
        }
        if social.away >= 45 && social.stage == 0 {
            social.stage=1
            enterState(.action,clip:"look",now:now, autonomous:true)
            respond("?",.systemTeal)
            return
        }
        if social.stage >= 2 {
            if social.away < 150 { return }
            // A nap always ends by itself, even with no further input.
            social.rest()
            stateTimeLeft=3
            nextLifeAt=now+18
            nextVisitAt=now+15
        }
        if (view.sample?.clip.spec.id == "gaze" || view.sample?.clip.spec.id == "breath") && social.watching < 1.4 { return }
        stateTimeLeft -= dt
        if curiosity.target != nil {return}
        if exploring && seekSill && visit == nil && now >= nextVisitAt {
            nextVisitAt = now + PetRuntime.random(18...36)
            if let sillHit = nearbySill(in: rect) {
                startVisit(sillHit,in:rect,now:now)
                return
            }
        }
        if lifeEnabled && now >= nextLifeAt && (!canRespond || social.away < 40 || (social.away > 50 && social.away < 114)) {
            nextLifeAt = now + PetRuntime.random(18...38)
            let pick = nextLifeAction()
            facingLeft = false
            enterState(.action, clip: pick, now: now, autonomous:true)
            return
        }
        if mode == .free && stateTimeLeft <= 0 {
            chooseTarget(in: rect)
        }
    }
}
