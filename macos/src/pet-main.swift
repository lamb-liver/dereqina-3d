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

    // Stored state stays on the controller. Behavior lives in Companion* extensions.
    let testing = CommandLine.arguments.contains("--self-test")

    var pack: PetPack!

    var panel: NSPanel!

    var closePanel: NSPanel!

    let view = Pet3DView(frame: .zero)

    var statusItem: NSStatusItem!

    var sizing = PetSizes()

    var widthPt = 144

    var sizeSaveTimer:Timer?

    var pinned = true

    var settingsWindow: SettingsWindowController?

    var stayOnSill = false

    var originalScreenMissing = false

    var loginItemError = ""

    var loginKind: Product.LoginKind = .disabled

    var lastAnnounced = ""

    var mode: CompanionMode = .free

    var ruleQuiet = false

    var foregroundRule = AppRule.automatic

    var ruleName: String?

    var foregroundRuleID: String?

    private(set) var temporaryUntil: Date?

    var curiosity=Curiosity()

    var motionResponse=FollowThrough()

    var approaching: CGPoint?

    var perch = PerchObservation()

    var exploreEnabled = true

    var approachCursor = true

    var seekSill = true

    var reduceMotionPreference: Bool?

    private var appliedReduceMotion = false

    var passHotkey = HotkeyChord()

    var hideHotkey = HotkeyChord()

    var hotkeyNotice = ""

    var companionOnly = false

    var avoidFullscreen = DesktopFlag.avoidFullscreen.read(PetRuntime.defaults)

    var batterySaverEnabled = DesktopFlag.batterySaver.read(PetRuntime.defaults)

    var onBatteryPower = false

    var nextBatteryCheck: Double = 0

    let hotkeys = HotkeyRegistration()

    var activeReminder: LocalReminder? {
        didSet { if activeReminder != oldValue { refreshingReminder = nil } }
    }

    var refreshingReminder: LocalReminder?

    var reminderBanner: (text: String, until: Double)?

    var freeRoamDesktop = DesktopFlag.freeRoamDesktop.read(PetRuntime.defaults)

    var patAt: Double?

    var social = SocialState(defaults: PetRuntime.defaults)

    var responsive = true

    var liftTime = 0.0
    var lastGrabUpdate = 0.0

    var gazeReference:CGPoint?

    var emotesEnabled = true

    var cursorNearby = false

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

    var singleTap: Timer?

    var pendingTap: PetTouch?
    var grabbedDialogue = ""
    var pendingDialogue = ""

    var tapRepeat = TapRepeat()

    var grabSpeech = GrabSpeech()

    var candidate: ClickCandidate?

    var deferredSize: Int?

    var crossfadeElapsed: Double = 1.0

    var crossfadeDuration: Double = 0.13

    var phaseOffset = 0

    var state: PetState = .idle

    var activeClipID = "idle"

    var autonomousAction = false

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

    var drop: DropPlan?

    var dragMotion = DragMotion()

    var held: CGPoint? {
        didSet { if held == nil { clearPreview() } }
    }

    var grabStart = CGPoint.zero

    var lastCursorSpeed = 0.0

    var lastPointer = CGPoint.zero

    var dragged = false

    var interaction = CompanionInteraction()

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

    var checkedLaunch = false

    var checkedCrest = false

    var walkGoal: CGFloat?

    var walkSpeed: Double = 0

    var turnWait = 0.0

    var deferredWalk: CGFloat?

    var pendingWalkLeft = false

    var midWalkPaused = false

    var squash = LandingSquash()

    var sway = DragSway()

    var turnGate = TurnGate()

    var gazeGate = GazeHysteresis()

    var life = BehaviorScheduler()

    var inactivity = InactivityWatch()

    var glance = GlanceWatch()

    var lastUserCursor: CGPoint?

    var releaseBridge: String?

    var walkCycles = 0

    var walkElapsed = 0.0

    var walkSpan: CGFloat = 0

    var walkOrigin: CGFloat = 0

    var gaitClipTime: Double = 0

    var refuge: CGRect?

    var shielded: Bool?

    var clearSince: Double?

    var snoozeUntil: Date?

    let desktopMonitor = DesktopMonitor()

    var appRules = [String:AppRule]()

    var extraGames = Set<String>()

    var timer: Timer?

    var activityTimer: Timer?

    var previousTime: Double = 0

    var packCheck: UUID?
    var packMessage = ""
    var packDialogueWarning = ""
    var packJob: DispatchWorkItem?

    let packQueue = DispatchQueue(label: "local.dereqina.pet3d.pack", qos: .userInitiated)

    var invalidSeatSince: Double?

    private(set) var secondaryKey: String?

    private var recoveryPending = false

    var hoverPanel: NSPanel?

    var hoverBar: PetHoverBarView?

    var hintPanel: NSPanel?

    var hintView: PetHintView?

    var hintHideAt: Double = 0

    var talking = false

    var hoverEnergyHint = false

    lazy var dialogue: Dialogue = {
        let file = PetRuntime.resources?.appendingPathComponent("dialogue.inc")
        return Dialogue(source: file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")
    }()

    var hoverChromeEnabled = true

    var batteryPillEnabled = PetRuntime.defaults.object(forKey: "pet.hoyolab.hoverPill") as? Bool ?? true

    var lastStatusIconKey = ""

    var lastBatteryPillAt: Double = 0

    let energy: EnergySession

    init(energy: EnergySession = EnergySession()) {
        self.energy = energy
        super.init()
    }

    var hoyolabTimer: Timer?

    var screensAsleep = false

    var introReplayPending = false

    lazy var introSeen = PetRuntime.defaults.bool(forKey: "pet.seenIntroHint")

    static let appNotifications = [
        NSWorkspace.didLaunchApplicationNotification,
        NSWorkspace.didActivateApplicationNotification,
        NSWorkspace.didTerminateApplicationNotification
    ]

    var placement = DesktopPlacement()

    var desktopChangePending = false

    var revealAfterScan = false


    var quiet: Bool { mode == .quiet || ruleQuiet }

    var passSources: Product.PassSources {
        .init(preferenceManual: lockClickThrough, timed: temporaryUntil != nil, rule: ruleQuiet)
    }

    var passThrough: Bool { Product.effectivePass(passSources) }

    var exploring:Bool { canAutonomous && mode == .free }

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

    func observeMotionChanges(in center: NotificationCenter) {
        appliedReduceMotion = reduceMotionEnabled
        center.addObserver(self, selector: #selector(motionPreferenceChanged),
                           name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    @objc func motionPreferenceChanged() {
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

    var globalHotkeysEnabled: Bool { (passHotkey.assigned && passHotkey.registered) || (hideHotkey.assigned && hideHotkey.registered) }

    private var batterySaverActive: Bool { batterySaverEnabled && onBatteryPower }

    var effectiveLowPower: Bool { lowPowerMode || batterySaverActive }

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

    // Only the completed display scan can release a held reminder. Never consume

    // one while the previous foreground app is still being replaced.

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

    func seatedReply(_ zone:PetTouch) {
        let id=(zone == .leftShoe || zone == .rightShoe) ? "swing":"seatpat"
        guard pack.hasClip(id), activeClipID != id else { return }
        if id == "seatpat", activeClipID == "perch", pack.builtInPoses, !reduceMotionEnabled {
            let frames = CompanionTransitions.framesUntilPat(from: frameIndex)
            if frames > 0 {
                patAt = patAt ?? (clipTime + Double(frames) / 15)
                return
            }
        }
        enterState(.perched,clip:id,now:PetRuntime.uptime())
    }

    var canRespond: Bool { responsive && Polish.quietAllowsUserClick(quiet: quiet, interactive: status.interactive, passThrough: passThrough) }

    var lifeSources: Product.LifeSources {
        .init(preference: lifeEnabled, batteryPause: batterySaverActive,
              quietPause: mode == .quiet, systemLowPower: lowPowerMode, reducedMotion: reduceMotionEnabled,
              interactive: status.interactive, responses: responsive, pass: passSources)
    }

    var canAutonomous: Bool { Product.effectiveLife(lifeSources) }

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


    // Motion & State Machine

    // Drag & Gravity

    var inDescent: Bool { state.inDescent }

    // Window-Ledge Perch Tracking

    func playbackID(_ id:String) -> String {
        if pack.hasRightGait && !facingLeft && (id=="start" || id=="walk" || id=="stop") { return "right"+id }
        return id
    }

    // Game & Fullscreen Avoidance

    var panelSize: NSSize { PetSizes.size(widthPt) }

    var sitPoint: CGPoint {
        CGPoint(
            x: position.x + panel.frame.width * CGFloat(pack.manifest.sitXFrac),
            y: position.y + panel.frame.height * CGFloat(pack.manifest.seatYFrac)
        )
    }

    func installPack(_ loaded: PetPack, persist: Bool = true) {
        cancelTap()
        tapRepeat.reset()
        if talking {
            hintPanel?.orderOut(nil)
            hintHideAt = 0
            talking = false
        }
        if persist { rememberPack(loaded.rootURL) }
        pack = loaded
        PetSizes.adopt(loaded.manifest)
        applyPackDialogue()
        panel.colorSpace = loaded.hasPoses ? .sRGB : nil
        let now = PetRuntime.uptime()
        clearTravel()
        held = nil; dragged = false; grabSpeech.end(); queuedAction = nil
        interaction = CompanionInteraction(); facingLeft = false
        view.emote = nil
        view.clearDetail()
        view.dragTiltDeg = 0; view.currentImage = nil; view.sample = nil; view.endBlend()
        view.flipX = false; view.prevFlipX = false
        previousTime = now; nextVisitAt = now + 18; nextLifeAt = now + 14
        if let area = screen?.visibleFrame, refuge == nil {
            panel.setFrame(NSRect(origin: position, size: panelSize), display: true)
            position.x = max(area.minX, min(area.maxX - panel.frame.width, position.x))
            position.y = floorOrigin(in:area)
            panel.setFrame(NSRect(origin: position, size: panelSize), display: true)
            stateTimeLeft = PetRuntime.random(2.2...5.2)
        }
        if refuge != nil { enterState(.idle, clip: "idle", now: now) }
        else { enterState(.idle, clip: "idle", now: now) }
        panel.ignoresMouseEvents = true
        syncMenu()
    }

    // Optional session-only constraint. Never fall back to the main display.

    // MARK: - Lifecycle

    func loadPreferences(_ defaults: UserDefaults) {
        sizing = PetSizes.load(defaults)
        widthPt = sizing.fallback
        mode = CompanionMode.load(defaults)
        companionOnly = DesktopFlag.companionOnly.read(defaults)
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

    @objc private func invalidatePackRequest(_ note: Notification) {
        packCheck = nil
        packJob?.cancel()
        packJob = nil
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        NotificationCenter.default.addObserver(self, selector: #selector(invalidatePackRequest(_:)),
            name: NSApplication.willTerminateNotification, object: nil)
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

    func finishLaunching(_ candidate: PetPack?) {
        guard let loaded = candidate ?? (testing ? nil : requestStartupPack()) else {
            fputs("ERROR: No valid pack available.\n", stderr)
            exit(testing ? 1 : 0)
        }
        pack = loaded
        PetSizes.adopt(loaded.manifest)

        if testing {
            runSelfTest()
            exit(0)
        }

        applySavedCharacterPack()
        applyPackDialogue()
        checkSessionScreen()
        loadPlacement(PetRuntime.defaults)
        panel = PetChromePanel(size: panelSize, hasShadow: false)
        panel.colorSpace = pack.hasPoses ? .sRGB : nil
        applyPinnedLevels()
        panel.ignoresMouseEvents = true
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
        closePanel = PetChromePanel(size: btnSize)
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
        updateAppObservers()
        for name in [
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
        startHoYoLABIfLinked()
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
        case "tilt": return "慢慢歪頭"
        case "twirl": return "繞繞側髮"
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
        case .perched where activeClipID=="seattilt": return "坐著歪頭"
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
        view.emote = EmoteParticle(text:glyph, color:color, startXFrac:0.78, startYFrac:0.62, driftX:3)
    }

    // Temporary pass-through never writes the user's permanent setting.

    @objc func temporaryPass() { startTemporaryPass(until: PetRuntime.now().addingTimeInterval(600)) }
    var canStartTemporaryPass: Bool { !passThrough && status.interactive && held == nil }

    func startTemporaryPass(until end: Date) {
        guard canStartTemporaryPass, end > PetRuntime.now() else { return }
        cancelTap()
        tapRepeat.reset()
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
        if let end = temporaryUntil {
            input.passTimed = true
            input.passMinutesLeft = max(1, Int(ceil(end.timeIntervalSince(PetRuntime.now()) / 60)))
        }
        input.powerPaused = effectiveLowPower && lifeEnabled
        input.quiet = mode == .quiet
        input.companionOnly = companionOnly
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

}
