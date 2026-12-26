import AppKit

extension Companion3D: NSMenuDelegate {
    // Build only on opening. Each root owns its submenus and reads the same state.
    func menuWillOpen(_ menu: NSMenu) { menuOpen = true }
    func menuDidClose(_ menu: NSMenu) {
        menuOpen = false
        previousTime = PetRuntime.uptime()
        resetSeatObservation()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        expirePass(at: PetRuntime.now())
        menu.removeAllItems()
        populate(menu, context: false)
    }

    var canOpenPetMenu: Bool {
        status.interactive && !passThrough && !menuOpen && held == nil && panel?.isVisible == true
    }

    func openPetMenu(event: NSEvent? = nil, anchor: NSView? = nil) {
        guard canOpenPetMenu else { return }
        let menu = contextMenu()
        menuOpen = true
        defer { menuOpen = false; resetSeatObservation() }
        let point = anchor?.window.map { CGPoint(x: $0.frame.minX, y: $0.frame.minY - 4) }
            ?? CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        setHoverBar(visible: false, animated: false)
        if let event { NSMenu.popUpContextMenu(menu, with: event, for: view) }
        else { menu.popUp(positioning: nil, at: point, in: nil) }
    }

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        populate(menu, context: true)
        return menu
    }

    func populate(_ m: NSMenu, context: Bool) {
        refreshLoginItemStatus()
        m.autoenablesItems = false
        let current = status
        @discardableResult
        func add(_ parent: NSMenu, _ title: String, _ icon: String, _ action: Selector?, checked: Bool = false) -> NSMenuItem {
            let entry = parent.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            if !icon.isEmpty { entry.image = PetIcons.menuIcon(icon) }
            entry.state = checked ? .on : .off
            return entry
        }
        func group(_ parent: NSMenu, _ title: String, _ icon: String) -> NSMenu {
            let sub = NSMenu(title: title)
            sub.autoenablesItems = false
            add(parent, title, icon, nil).submenu = sub
            return sub
        }
        func note(_ parent: NSMenu, _ text: String) {
            add(parent, text, "", nil).isEnabled = false
        }
        func packMenu() {
            let sub = group(m, "角色包", "person.2")
            let current = PetRuntime.defaults.string(forKey: "pet.activePackId") ?? "dereqina"
            let builtin = add(sub, "德蕾琪娜", "", #selector(selectCharacterPack(_:)), checked: current == "dereqina" || current.isEmpty)
            builtin.representedObject = "dereqina"
            if !packMessage.isEmpty { note(sub, packMessage) }
            if !packDialogueWarning.isEmpty { note(sub, packDialogueWarning) }
            for listing in CharacterPackCatalog.scan() {
                if !listing.problem.isEmpty { note(sub, listing.problem); continue }
                let item = add(sub, listing.title, "", #selector(selectCharacterPack(_:)), checked: current == listing.id)
                item.representedObject = listing
            }
            sub.addItem(.separator())
            add(sub, "打開角色包資料夾", "folder", #selector(openCharacterPackFolder))
        }
        func dialogueMenu() {
            let sub = group(m, "對話台詞", "text.bubble")
            note(sub, dialogue.usingCustom ? "使用自訂台詞" : "使用內建台詞")
            add(sub, "開啟台詞檔…", "doc.text", #selector(openDialogueFile))
            add(sub, "重新載入台詞", "arrow.clockwise", #selector(reloadDialogue))
            add(sub, "恢復內建台詞（保留自訂檔）", "arrow.uturn.backward", #selector(restoreDialogue))
        }
        func batteryMenu() {
            let sub = group(m, "絕區零電量", "bolt.fill")
            add(sub, "完全離線", "", #selector(toggleOffline), checked: energy.offline)
            add(sub, "收起時停止同步", "", #selector(toggleHiddenSync), checked: energy.pauseWhenHidden).isEnabled = !energy.offline
            sub.addItem(.separator())
            if energy.linked {
                let now = Date()
                let live = energy.snapshot?.live(at: now)
                let line = add(sub, energy.statusLine(at: now), "", nil)
                line.isEnabled = false
                line.image = PetIcons.zzzBattery(current: live?.current, max: live?.max ?? 240)
                if !energy.offline, let error = energy.error, energy.snapshot != nil {
                    note(sub, "⚠︎ " + error)
                }
                var extras: [String] = []
                if let v = energy.vitality { extras.append("每日活躍 \(v.0)/\(v.1)") }
                if let c = energy.cardSign { extras.append(c ? "刮刮卡已完成" : "刮刮卡未完成") }
                if let s = energy.videoStore { extras.append("錄影帶店 " + s) }
                if !extras.isEmpty { note(sub, extras.joined(separator: " · ")) }
                note(sub, energy.accountLabel)
                sub.addItem(.separator())
                add(sub, energy.fetching ? "重新整理中…" : energy.retryTitle, "refresh", #selector(refreshHoYoLABFromMenu)).isEnabled = energy.canRefresh
                add(sub, "懸停時顯示電量膠囊", "", #selector(toggleBatteryPill), checked: batteryPillEnabled)
                add(sub, energy.unlinkTitle, "", #selector(unlinkHoYoLAB))
            } else if energy.needsCleanup {
                add(sub, "重試清除鑰匙圈資料…", "", #selector(unlinkHoYoLAB))
            } else {
                add(sub, "連動 HoYoLAB 即時電量…", "", #selector(setupHoYoLAB)).isEnabled = energy.canLink
            }
            sub.addItem(.separator())
            add(sub, "手動輸入目前電量…", "timer", #selector(promptZZZBatteryReminder))
        }
        func modeChoices() {
            let modes = group(m, "陪伴模式", "person")
            for option in CompanionMode.allCases {
                let icon = option == .quiet ? "moon" : (option == .stay ? "mappin" : "figure.walk")
                let item = add(modes, option.title, icon, #selector(selectMode(_:)), checked: mode == option)
                item.representedObject = option.rawValue
                item.toolTip = option.hint
            }
        }
        func seatActions(_ parent: NSMenu) {
            add(parent, stayOnSill ? "取消留在這個窗沿" : "留在這個窗沿", "mappin", #selector(toggleStayOnSill))
            add(parent, "起身", "figure.stand", #selector(standUp))
            if state == .perched && canRespond && pack.hasPoses {
                add(parent, "晃晃腳", "shoeprints.fill", #selector(kickFeet))
            }
        }
        func actions(_ parent: NSMenu, perchedPrefix: Bool) {
            let seated = seat != nil && state != .rising
            if seated && !context { seatActions(parent) }
            let prefix = (perchedPrefix && seated) ? "起身後" : ""
            add(parent, prefix + "打招呼", "hand.wave", #selector(doGreeting))
            add(parent, prefix + "整理頭髮", "sparkles", #selector(doTuck))
            let label = pack.stretchLimit == nil ? "伸懶腰" : (pack.stretchEnabled ? "伸懶腰（短版）" : "伸懶腰（影格觸頂）")
            let stretch = add(parent, prefix + label, "figure.arms.open", #selector(doStretch))
            stretch.isEnabled = pack.stretchEnabled
            if pack.hasPoses { add(parent, prefix + "歪頭笑", "face.smiling", #selector(smile)) }
            add(parent, prefix + "打瞌睡", "moon.zzz", #selector(doze))
        }
        func sizeAndPlace(_ parent: NSMenu) {
            let selected = selectedWidth
            let sizes = group(parent, "大小與位置", "arrow.up.left.and.arrow.down.right")
            let control = WidthControl(width: selected, deferred: sizeBusy, current: widthPt)
            let sliderItem = NSMenuItem()
            sliderItem.view = control
            sizes.addItem(sliderItem)
            var presets = [NSMenuItem]()
            for (i, label) in ["小", "標準", "中大", "大"].enumerated() {
                let item = add(sizes, "\(label) · \(PetSizes.presets[i]) pt", "", #selector(changeSize(_:)))
                item.tag = i
                presets.append(item)
            }
            sizes.addItem(.separator())
            let smaller = add(sizes, "縮小 1 pt", "", #selector(stepWidth(_:)))
            smaller.tag = -1
            let larger = add(sizes, "放大 1 pt", "", #selector(stepWidth(_:)))
            larger.tag = 1
            func updateSizeItems(_ width: Int) {
                smaller.isEnabled = width > PetSizes.range.lowerBound
                larger.isEnabled = width < PetSizes.range.upperBound
                for preset in presets { preset.state = PetSizes.presets[preset.tag] == width ? .on : .off }
            }
            updateSizeItems(selected)
            control.changed = { [weak self] value in
                guard let self else { return }
                self.requestWidth(value)
                updateSizeItems(self.selectedWidth)
            }
            sizes.addItem(.separator())
            add(sizes, fixedPosition == nil ? "記住底部位置" : "更新底部位置", "mappin", #selector(rememberPosition))
            if let fixed = fixedPosition {
                let recall = add(sizes, "回到固定位置", "arrow.uturn.backward", #selector(restoreHome))
                recall.isEnabled = displayFor(fixed) != nil
                if !recall.isEnabled { recall.toolTip = "重新連接原螢幕後即可回到固定位置。" }
                add(sizes, "清除固定位置", "trash", #selector(forgetPosition))
            }
            add(sizes, "移到此螢幕", "arrow.up.right.square", #selector(place)).toolTip = "移到游標所在螢幕的桌面中央"
            fillScreenMenu(sizes)
        }

        let input = currentStatusInput()
        let controls = Product.MenuControls(input)
        func visibilityItem() {
            add(m, Safety.menuTitle(controls.visibility.rawValue, chord: hideHotkey), snoozeUntil == nil ? "eye.slash" : "sun.max",
                snoozeUntil == nil ? #selector(toggleHideShow) : #selector(toggleSnooze)).keyEquivalent = "h"
        }
        func passItem() {
            let title = temporaryUntil == nil ? "滑鼠穿透" : "結束計時穿透"
            add(m, Safety.menuTitle(title, chord: passHotkey), "cursorarrow",
                #selector(toggleLockClickThrough), checked: lockClickThrough).keyEquivalent = "p"
            let annotation = Product.passAnnotation(passSources)
            if !annotation.isEmpty { note(m, annotation) }
        }
        let summary = Product.statusSummary(input)
        note(m, summary)
        if !input.queuedAction.isEmpty && input.queuedAction != summary {
            note(m, input.queuedAction)
        }
        for command in controls.shortcuts {
            let title = command.rawValue
            switch command {
            case .restoreInteraction:
                add(m, title, "cursorarrow", #selector(recoverInteraction))
            case .editRule:
                let edit = add(m, title, "slider.horizontal.3", #selector(editCurrentRule(_:)))
                edit.representedObject = foregroundRuleID
            case .rules:
                add(m, title, "list.bullet", #selector(showActiveRules))
            case .place:
                add(m, title, "arrow.up.right.square", #selector(place))
            case .cancelQueued:
                add(m, title, "xmark.circle", #selector(cancelQueuedAction))
            case .show, .hide:
                break // The visibility item has its own slot in each menu.
            }
        }

        if context {
            if current.interactive && seat != nil && state != .rising {
                seatActions(m)
                actions(group(m, "起身後互動", "hand.wave"), perchedPrefix: false)
            } else if current.interactive {
                actions(group(m, "互動", "hand.wave"), perchedPrefix: false)
            }
            m.addItem(.separator())
            modeChoices()
            dialogueMenu()
            packMenu()
            if canAdjustWidth { sizeAndPlace(m) }
            passItem()
            visibilityItem()
            m.addItem(.separator())
            add(m, "設定…", "slider.horizontal.3", #selector(openSettings)).keyEquivalent = ","
            add(m, "操作說明", "info", #selector(showUsageHelp))
            return
        }

        visibilityItem()
        passItem()
        let timed = group(m, "計時選項", "clock")
        for mins in [10, 30, 60] {
            add(timed, "收起 \(mins) 分鐘", "", #selector(hideFor(_:))).tag = mins
        }
        add(timed, "滑鼠穿透 10 分鐘", "timer", #selector(temporaryPass)).isEnabled = canStartTemporaryPass
        m.addItem(.separator())
        modeChoices()
        if current.interactive { actions(group(m, "互動", "hand.wave"), perchedPrefix: seat != nil) }
        if canAdjustWidth { sizeAndPlace(m) }
        let rem = group(m, "提醒", "bell")
        if let line = reminderInspectLine() {
            note(rem, line)
            if activeReminder != nil { add(rem, "取消提醒", "xmark.circle", #selector(cancelReminder)) }
            rem.addItem(.separator())
        }
        add(rem, "25 分鐘後提醒休息", "cup.and.saucer", #selector(remindRest25))
        add(rem, "45 分鐘後提醒喝水", "drop", #selector(remindWater45))
        batteryMenu()
        dialogueMenu()
        packMenu()
        add(m, "設定…", "slider.horizontal.3", #selector(openSettings)).keyEquivalent = ","
        add(m, "操作說明", "info", #selector(showUsageHelp))
        add(m, "結束德蕾琪娜 3D", "power", #selector(quitApp)).keyEquivalent = "q"
    }

    func fillScreenMenu(_ screenMenu: NSMenu) {
        for (index,display) in PetRuntime.screens().enumerated() {
            guard allowed(display), let key = screenKey(display) else { continue }
            let name = Product.clipScreenName(display.localizedName)
            let entry = screenMenu.addItem(withTitle:"\(index+1) · \(name) · \(rememberedWidth(display)) pt", action:#selector(selectDisplay(_:)), keyEquivalent:"")
            entry.toolTip = display.localizedName
            entry.target = self
            entry.representedObject = key
            entry.state = display == screen ? .on : .off
            entry.isEnabled = canSelectDisplay(display)
        }
    }
}
