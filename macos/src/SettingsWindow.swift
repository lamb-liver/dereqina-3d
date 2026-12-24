import AppKit

final class SettingsWindowController: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    weak var companion: Companion3D?
    private let tabs = NSTabView()
    private var sizeField: NSTextField?
    private var displayedWidth: Int?
    private var sizeStepper: NSStepper?
    private var sizeTitle: NSTextField?
    private var sizeButtons = [NSButton]()
    private var screenButtons = [(NSScreen, NSButton)]()
    private var loginButton: NSButton?
    private var loginNotice: NSTextField?
    private var replayButton: NSButton?
    private var motionNotice: NSTextField?
    private var rulePopup: NSPopUpButton?

    convenience init(companion: Companion3D) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 460),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "德蕾琪娜 3D 設定"
        window.isReleasedWhenClosed = false
        window.center()
        self.init(window: window)
        self.companion = companion
        window.delegate = self
        build()
    }

    func show(tab: String? = nil, ruleID: String? = nil) {
        companion?.refreshLoginItemStatus()
        reload()
        if let tab, let item = tabs.tabViewItems.first(where: { $0.label == tab }) {
            tabs.selectTabViewItem(item)
        }
        if let ruleID, let popup = rulePopup {
            if let item = popup.itemArray.first(where: { ($0.representedObject as? String) == ruleID }) {
                popup.select(item)
            }
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        companion?.refreshLoginItemStatus()
    }

    func windowWillClose(_ notification: Notification) {
        companion?.settingsWindow = nil
    }

    private func build() {
        guard let window else { return }
        tabs.frame = window.contentView?.bounds ?? .zero
        tabs.autoresizingMask = [.width, .height]
        for title in ["一般", "外觀", "行為", "桌面", "提醒", "支援"] {
            let item = NSTabViewItem(identifier: title)
            item.label = title
            item.view = NSView(frame: NSRect(x: 0, y: 0, width: 540, height: 400))
            tabs.addTabViewItem(item)
        }
        window.contentView = tabs
        reload()
    }

    func reload() {
        guard companion != nil else { return }
        fillGeneral(tabs.tabViewItem(at: 0).view!)
        fillAppearance(tabs.tabViewItem(at: 1).view!)
        fillBehavior(tabs.tabViewItem(at: 2).view!)
        reloadDesktop()
        reloadReminders()
        fillSupport(tabs.tabViewItem(at: 5).view!)
    }

    private func stack(in view: NSView) -> NSStackView {
        view.subviews.forEach { $0.removeFromSuperview() }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 16)
        ])
        return stack
    }

    private func checkbox(_ title: String, on: Bool, action: Selector) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: self, action: action)
        button.state = on ? .on : .off
        return button
    }

    private func note(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.textColor = .secondaryLabelColor
        label.font = .systemFont(ofSize: 12)
        return label
    }

    private func fillGeneral(_ view: NSView) {
        guard let pet = companion else { return }
        let stack = stack(in: view)
        let login = checkbox("登入時啟動", on: pet.launchAtLoginEnabled, action: #selector(toggleLogin(_:)))
        loginButton = login
        stack.addArrangedSubview(login)
        let status = note("")
        status.maximumNumberOfLines = 2
        status.lineBreakMode = .byTruncatingTail
        loginNotice = status
        stack.addArrangedSubview(status)
        updateLoginStatus()
        let openLogin = NSButton(title: "打開系統設定的登入項目", target: self, action: #selector(openLoginItems))
        stack.addArrangedSubview(openLogin)
        stack.addArrangedSubview(note("快捷鍵預設未指定。指定後若註冊失敗，選單不會顯示該快捷鍵。"))
        func title(_ name: String, _ key: HotkeyChord) -> String {
            guard key.assigned else { return "設定\(name)快捷鍵…" }
            let state = key.conflict ? "與系統衝突" : (Safety.advertised(key) ? "已啟用" : "未註冊")
            return "更改\(name)快捷鍵（\(key.label) · \(state)）"
        }
        let pass = NSButton(title: title("穿透", pet.passHotkey), target: self, action: #selector(assignPass))
        let hide = NSButton(title: title("收起", pet.hideHotkey), target: self, action: #selector(assignHide))
        let clear = NSButton(title: "清除快捷鍵", target: self, action: #selector(clearHotkeys))
        clear.isEnabled = pet.passHotkey.assigned || pet.hideHotkey.assigned
        stack.addArrangedSubview(pass)
        stack.addArrangedSubview(hide)
        stack.addArrangedSubview(clear)
        if !pet.hotkeyNotice.isEmpty { stack.addArrangedSubview(note(pet.hotkeyNotice)) }
        stack.addArrangedSubview(NSButton(title: "操作說明", target: self, action: #selector(showHelp)))
        let replay = NSButton(title: "重播操作提示", target: self, action: #selector(replayIntro))
        replayButton = replay
        stack.addArrangedSubview(replay)
        updateReplayStatus()
        stack.addArrangedSubview(NSButton(title: "重設為預設值…", target: self, action: #selector(resetSettings)))
    }

    func updateLoginStatus() {
        guard let pet = companion, let loginNotice else { return }
        let text = "登入項目：" + pet.loginItemStatusText
        loginButton?.state = pet.launchAtLoginEnabled ? .on : .off
        guard loginNotice.stringValue != text else { return }
        loginNotice.stringValue = text
        loginNotice.toolTip = text
        loginNotice.setAccessibilityValue(text)
    }

    func updateReplayStatus() {
        let pending = companion?.introReplayPending == true
        replayButton?.title = pending ? "角色顯示後將重播操作提示" : "重播操作提示"
        replayButton?.isEnabled = !pending
    }

    private func fillAppearance(_ view: NSView) {
        guard let pet = companion else { return }
        let stack = stack(in: view)
        let title = NSTextField(labelWithString: "角色寬度")
        sizeTitle = title
        stack.addArrangedSubview(title)
        sizeButtons.removeAll()
        let presets = NSStackView()
        presets.orientation = .horizontal
        presets.spacing = 8
        for (i, label) in ["小 108", "標準 144", "中大 180", "大 216"].enumerated() {
            let button = NSButton(title: label, target: self, action: #selector(choosePreset(_:)))
            button.tag = PetSizes.presets[i]
            sizeButtons.append(button)
            presets.addArrangedSubview(button)
        }
        stack.addArrangedSubview(presets)
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        let field = NSTextField(string: "\(pet.selectedWidth)")
        field.delegate = self
        field.widthAnchor.constraint(equalToConstant: 72).isActive = true
        field.setAccessibilityLabel("角色寬度，單位為點")
        sizeField = field
        displayedWidth = pet.selectedWidth
        let stepper = NSStepper()
        stepper.minValue = 108
        stepper.maxValue = 216
        stepper.increment = 1
        sizeStepper = stepper
        stepper.valueWraps = false
        stepper.setAccessibilityLabel("微調角色寬度，單位為點")
        stepper.integerValue = pet.selectedWidth
        stepper.target = self
        stepper.action = #selector(stepSize(_:))
        row.addArrangedSubview(field)
        row.addArrangedSubview(stepper)
        row.addArrangedSubview(NSTextField(labelWithString: "pt，可用鍵盤上下微調"))
        stack.addArrangedSubview(row)
        updatePlacement()
        stack.addArrangedSubview(checkbox("滑鼠停在她身上時顯示浮動工具列", on: pet.hoverChromeEnabled, action: #selector(toggleHover(_:))))
        stack.addArrangedSubview(checkbox("減少動態效果", on: pet.reduceMotionPreference ?? false, action: #selector(toggleReduceMotion(_:))))
        let notice = note("macOS 已開啟減少動態效果。")
        motionNotice = notice
        stack.addArrangedSubview(notice)
        updateMotionNotice()
        stack.addArrangedSubview(note("工具列會在停留約 0.3 秒後出現。按下後拖出按鈕範圍會取消。"))
    }

    func updateMotionNotice() {
        guard let pet = companion else { return }
        motionNotice?.isHidden = !pet.reduceMotionEnabled || pet.reduceMotionPreference == true
    }

    private var modePopup: NSPopUpButton?
    func updateMode() {
        if let pet = companion { modePopup?.selectItem(withTitle: pet.mode.title) }
    }

    private var lifeNotice: NSTextField?
    func updateLifeNotice() {
        guard let pet = companion, let lifeNotice else { return }
        let text = Product.lifeAnnotation(pet.lifeSources)
        guard lifeNotice.stringValue != text else { return }
        lifeNotice.stringValue = text
        lifeNotice.isHidden = text.isEmpty
    }

    private func fillBehavior(_ view: NSView) {
        guard let pet = companion else { return }
        let stack = stack(in: view)
        stack.addArrangedSubview(checkbox("自主小動作", on: pet.lifeEnabled, action: #selector(toggleLife(_:))))
        let notice = note("")
        notice.isHidden = true
        lifeNotice = notice
        stack.addArrangedSubview(notice)
        updateLifeNotice()
        stack.addArrangedSubview(checkbox("靠近游標", on: pet.approachCursor, action: #selector(toggleApproach(_:))))
        let ledge = checkbox("自己找窗沿", on: pet.seekSill && !pet.companionOnly, action: #selector(toggleSeekSill(_:)))
        ledge.isEnabled = !pet.companionOnly
        stack.addArrangedSubview(ledge)
        stack.addArrangedSubview(checkbox("滑鼠輕撫頭部", on: pet.strokesEnabled, action: #selector(toggleStrokes(_:))))
        stack.addArrangedSubview(checkbox("眼神注視與互動反應", on: pet.responsive, action: #selector(toggleGaze(_:))))
        let modes = NSPopUpButton()
        for option in CompanionMode.allCases {
            modes.addItem(withTitle: option.title)
            modes.lastItem?.representedObject = option.rawValue
            modes.lastItem?.toolTip = option.hint
        }
        modePopup = modes
        updateMode()
        modes.target = self
        modes.action = #selector(chooseMode(_:))
        stack.addArrangedSubview(NSStackView(views: [NSTextField(labelWithString: "陪伴模式"), modes]))
        stack.addArrangedSubview(checkbox("自由桌面漫步（不強制掉落）", on: pet.freeRoamDesktop, action: #selector(toggleRoam(_:))))
        stack.addArrangedSubview(note(pet.companionOnly
            ? "純桌面陪伴模式已暫停窗沿互動。可在「桌面」關閉此模式，恢復原有偏好。"
            : "自由活動時可分別開關靠近游標與自己找窗沿。原地陪伴保留小動作。關閉互動反應後，點擊只保留基本反應。"))
    }

    func reloadDesktop() {
        guard let pet = companion else { return }
        screenButtons.removeAll()
        let stack = stack(in: tabs.tabViewItem(at: 3).view!)
        stack.addArrangedSubview(checkbox("純桌面陪伴模式", on: pet.companionOnly, action: #selector(toggleCompanionOnly)))
        let privacy = note("停止偵測前景 App、行程路徑與視窗，暫停 App 規則、遊戲避讓和窗沿吸附。保留滑鼠互動與提醒。角色可能出現在遊戲或簡報上。")
        privacy.preferredMaxLayoutWidth = 488
        stack.addArrangedSubview(privacy)
        let avoid = checkbox("全螢幕自動避讓", on: pet.avoidFullscreen && !pet.companionOnly, action: #selector(toggleAvoid(_:)))
        avoid.isEnabled = !pet.companionOnly
        stack.addArrangedSubview(NSStackView(views: [
            checkbox("永遠置頂", on: pet.pinned, action: #selector(togglePin(_:))),
            checkbox("跟隨所有桌面", on: pet.followAllSpaces, action: #selector(toggleSpaces(_:))),
            avoid
        ]))
        stack.addArrangedSubview(NSTextField(labelWithString: "螢幕"))
        for (index, display) in PetRuntime.screens().enumerated() {
            let button = NSButton(title: "", target: self, action: #selector(chooseScreen(_:)))
            button.identifier = pet.screenKey(display).map { NSUserInterfaceItemIdentifier($0) }
            button.tag = index + 1
            button.toolTip = display.localizedName
            button.setAccessibilityHelp(display.localizedName)
            screenButtons.append((display, button))
            stack.addArrangedSubview(button)
        }
        updatePlacement()
        rulePopup = nil
        guard !pet.companionOnly else {
            stack.addArrangedSubview(note("已保留原有規則與窗沿偏好。關閉純桌面陪伴模式後即可恢復。"))
            return
        }
        stack.addArrangedSubview(NSTextField(labelWithString: "App 避讓規則"))
        let popup = NSPopUpButton()
        popup.autoenablesItems = false
        popup.addItem(withTitle: "選擇規則以編輯")
        for id in pet.appRules.keys.sorted() {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            let name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? id
            let rule = pet.appRules[id]!.title
            let item = NSMenuItem(title: Product.clipScreenName(name, maxChars: 24) + " · " + rule,
                                  action: nil, keyEquivalent: "")
            item.toolTip = name + " · " + rule
            item.representedObject = id
            popup.menu?.addItem(item)
        }
        popup.target = self
        popup.action = #selector(editRule(_:))
        popup.isEnabled = !pet.appRules.isEmpty
        rulePopup = popup
        stack.addArrangedSubview(popup)
        stack.addArrangedSubview(NSButton(title: "新增 App 規則…", target: self, action: #selector(addRule)))
        if pet.appRules.isEmpty { stack.addArrangedSubview(note("尚未指定 App。按「新增 App 規則…」即可選擇。")) }
    }

    private weak var energyLabel: NSTextField?
    private weak var energyButton: NSButton?
    func updateEnergyStatus() {
        guard let energy = companion?.energy else { return }
        energyLabel?.stringValue = energy.offline ? energy.statusLine() : (energy.error ?? energy.statusLine())
        energyButton?.title = energy.fetching ? "正在同步…" : energy.retryTitle
        energyButton?.isEnabled = energy.canRefresh
    }

    func reloadReminders() {
        fillReminders(tabs.tabViewItem(at: 4).view!)
    }

    private func fillReminders(_ view: NSView) {
        guard let pet = companion else { return }
        let stack = stack(in: view)
        let reminders = NSStackView(views: [
            NSButton(title:"25 分鐘後提醒休息", target:self, action:#selector(remindRest)),
            NSButton(title:"45 分鐘後提醒喝水", target:self, action:#selector(remindWater))
        ])
        if pet.activeReminder != nil {
            reminders.addArrangedSubview(NSButton(title:"取消提醒", target:self, action:#selector(cancelReminder)))
        }
        stack.addArrangedSubview(reminders)
        let offline = checkbox("完全離線", on:pet.energy.offline, action:#selector(Companion3D.toggleOffline))
        offline.target = pet
        let hidden = checkbox("收起時停止同步", on:pet.energy.pauseWhenHidden, action:#selector(Companion3D.toggleHiddenSync))
        hidden.target = pet
        hidden.isEnabled = !pet.energy.offline
        stack.addArrangedSubview(NSStackView(views:[offline, hidden]))
        stack.addArrangedSubview(note(pet.energy.offline
            ? "已停止所有 HoYoLAB 連線。手動估算、提醒與解除帳號仍可使用。"
            : "完全離線會停用驗證和同步。收起時停止同步只暫停背景更新。"))
        if pet.energy.linked { stack.addArrangedSubview(NSTextField(labelWithString:pet.energy.accountLabel)) }
        let label = note("")
        label.preferredMaxLayoutWidth = 475
        stack.addArrangedSubview(label)
        energyLabel = label
        let actions = NSStackView()
        if pet.energy.linked {
            let refresh = NSButton(title: pet.energy.retryTitle, target: self, action: #selector(refreshEnergy))
            energyButton = refresh
            actions.addArrangedSubview(refresh)
            actions.addArrangedSubview(NSButton(title:pet.energy.unlinkTitle,target:self,action:#selector(removeEnergy)))
        } else if pet.energy.needsCleanup {
            actions.addArrangedSubview(NSButton(title:"重試清除鑰匙圈資料…",target:self,action:#selector(removeEnergy)))
        } else {
            let link = NSButton(title:"連動絕區零電量…",target:self,action:#selector(setupEnergy))
            link.isEnabled = pet.energy.canLink
            actions.addArrangedSubview(link)
        }
        stack.addArrangedSubview(actions)
        updateEnergyStatus()
        if let line = pet.reminderInspectLine() {
            stack.addArrangedSubview(note(line))
        }
        stack.addArrangedSubview(checkbox("使用電池時自動省電", on: pet.batterySaverEnabled, action: #selector(toggleBattery(_:))))
    }

    private func fillSupport(_ view: NSView) {
        guard companion != nil else { return }
        let stack = stack(in: view)
        let version = NSTextField(labelWithString: Product.bundleVersionLabel())
        version.isSelectable = true
        stack.addArrangedSubview(version)
        stack.addArrangedSubview(note("Apple Silicon · macOS 13 以上"))
        stack.addArrangedSubview(note("移除前，先在「提醒」解除帳號連動，再到「一般」關閉登入時啟動。"))
        stack.addArrangedSubview(NSButton(title: "選擇影格包…", target: self, action: #selector(choosePack)))
        stack.addArrangedSubview(NSButton(title: "還原內建影格包", target: self, action: #selector(restorePack)))
        stack.addArrangedSubview(note("偏好存在本機。永久連動使用鑰匙圈，僅本次連動不儲存憑證。診斷不會上傳角色畫面。"))
        stack.addArrangedSubview(note("若角色收起或穿透後找不到，再打開一次 App 即可叫出恢復控制。"))
    }

    func updatePlacement() {
        guard let pet = companion else { return }
        let enabled = pet.canAdjustWidth
        let value = pet.selectedWidth
        let title = !enabled ? "角色寬度（\(pet.status.title)，暫時無法調整）" :
            (value == pet.widthPt ? "角色寬度" : "角色寬度（目前 \(pet.widthPt) pt，停穩後套用）")
        if sizeTitle?.stringValue != title { sizeTitle?.stringValue = title }
        if sizeField?.isEnabled != enabled {
            sizeField?.isEnabled = enabled
            sizeStepper?.isEnabled = enabled
            for button in sizeButtons { button.isEnabled = enabled }
        }
        if sizeStepper?.integerValue != value { sizeStepper?.integerValue = value }
        if displayedWidth != value {
            displayedWidth = value
            if let editor = sizeField?.currentEditor() {
                editor.string = String(value)
                editor.selectAll(nil)
            } else {
                sizeField?.stringValue = String(value)
            }
        }
        for (display, button) in screenButtons {
            let current = display == pet.screen
            let title = "\(button.tag) · " + Product.clipScreenName(display.localizedName) + (current ? "（目前）" : "")
            if button.title != title { button.title = title }
            let available = button.identifier != nil && pet.canSelectDisplay(display)
            if button.isEnabled != available { button.isEnabled = available }
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, field === sizeField, let pet = companion else { return }
        if let value = Int(field.stringValue.trimmingCharacters(in: .whitespaces)) {
            pet.requestWidth(value)
        }
        field.stringValue = String(pet.selectedWidth)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === sizeField, let pet = companion, pet.canAdjustWidth else { return false }
        let delta: Int
        if commandSelector == #selector(NSResponder.moveUp(_:)) { delta = 1 }
        else if commandSelector == #selector(NSResponder.moveDown(_:)) { delta = -1 }
        else { return false }
        let base = min(216, max(108, Int(textView.string) ?? pet.selectedWidth))
        pet.requestWidth(base + delta)
        if textView.string != String(pet.selectedWidth) { textView.string = String(pet.selectedWidth) }
        textView.selectAll(nil)
        return true
    }

    @objc private func toggleLogin(_ sender: NSButton) { companion?.toggleLaunchAtLogin() }
    @objc private func openLoginItems() { companion?.openLoginItemSettings() }
    @objc private func assignPass() { companion?.assignPassHotkey(); reload() }
    @objc private func assignHide() { companion?.assignHideHotkey(); reload() }
    @objc private func clearHotkeys() { companion?.clearHotkeys(); reload() }
    @objc private func showHelp() { companion?.showUsageHelp() }
    @objc private func replayIntro() { companion?.replayIntroHint() }
    @objc private func resetSettings() { companion?.confirmResetSettings(); reload() }
    @objc private func choosePreset(_ sender: NSButton) { companion?.requestWidth(sender.tag) }
    @objc private func stepSize(_ sender: NSStepper) { companion?.requestWidth(sender.integerValue) }
    @objc private func toggleHover(_ sender: NSButton) { companion?.toggleHoverChrome() }
    @objc private func toggleReduceMotion(_ sender: NSButton) { companion?.toggleReduceMotion() }
    @objc private func toggleLife(_ sender: NSButton) { companion?.toggleLife() }
    @objc private func toggleApproach(_ sender: NSButton) { companion?.toggleApproachCursor() }
    @objc private func toggleSeekSill(_ sender: NSButton) { companion?.toggleSeekSill() }
    @objc private func toggleStrokes(_ sender: NSButton) { companion?.toggleStrokes() }
    @objc private func toggleGaze(_ sender: NSButton) { companion?.toggleResponses() }
    @objc private func chooseMode(_ sender: NSPopUpButton) {
        guard let value = sender.selectedItem?.representedObject as? String,
              let choice = CompanionMode(rawValue: value) else { return }
        companion?.setMode(choice)
    }
    @objc private func toggleRoam(_ sender: NSButton) { companion?.toggleFreeRoamDesktop() }
    @objc private func togglePin(_ sender: NSButton) { companion?.togglePin() }
    @objc private func toggleSpaces(_ sender: NSButton) { companion?.toggleFollowAllSpaces() }
    @objc private func toggleCompanionOnly() {
        companion?.toggleCompanionOnly()
        fillBehavior(tabs.tabViewItem(at: 2).view!)
        reloadDesktop()
    }
    @objc private func toggleAvoid(_ sender: NSButton) { companion?.toggleAvoidFullscreen() }
    @objc private func chooseScreen(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue else { return }
        companion?.selectDisplayKey(key)
    }
    @objc private func editRule(_ sender: NSPopUpButton) {
        guard let id = sender.selectedItem?.representedObject as? String else { return }
        companion?.editAppRule(id)
        reload()
    }
    @objc private func addRule() { companion?.selectGame(); reload() }
    @objc private func remindRest() { companion?.remindRest25() }
    @objc private func remindWater() { companion?.remindWater45() }
    @objc private func cancelReminder() { companion?.cancelReminder() }
    @objc private func refreshEnergy() { companion?.refreshHoYoLABFromMenu(); reload() }
    @objc private func removeEnergy() { companion?.unlinkHoYoLAB() }
    @objc private func setupEnergy() { companion?.setupHoYoLAB(); reload() }
    @objc private func toggleBattery(_ sender: NSButton) { companion?.toggleBatterySaver() }
    @objc private func choosePack() { companion?.choosePackFromMenu(); reload() }
    @objc private func restorePack() { companion?.restoreBuiltInPack(); reload() }
}
