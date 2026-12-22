import AppKit
import Carbon.HIToolbox

final class HotkeyRegistration {
    fileprivate var passHotKeyRef: EventHotKeyRef?
    fileprivate var hideHotKeyRef: EventHotKeyRef?
    fileprivate var hotKeyHandlerRef: EventHandlerRef?
    fileprivate var nextHotkeyID: UInt32 = 0
    fileprivate var passID: UInt32?
    fileprivate var hideID: UInt32?

    fileprivate func unregister() {
        passID = nil
        hideID = nil
        if let ref = passHotKeyRef { UnregisterEventHotKey(ref); passHotKeyRef = nil }
        if let ref = hideHotKeyRef { UnregisterEventHotKey(ref); hideHotKeyRef = nil }
        if let ref = hotKeyHandlerRef { RemoveEventHandler(ref); hotKeyHandlerRef = nil }
    }
}

extension Companion3D {
    func loadHotkeys() {
        let defaults = PetRuntime.defaults
        func read(_ prefix: String) -> HotkeyChord {
            guard defaults.bool(forKey: prefix + ".assigned") else { return HotkeyChord() }
            let key = UInt32(exactly: defaults.integer(forKey: prefix + ".key")) ?? 0
            let mods = UInt32(exactly: defaults.integer(forKey: prefix + ".mods")) ?? 0
            return .binding(key: key, modifiers: mods)
        }
        passHotkey = read("pet.hotkey.pass")
        hideHotkey = read("pet.hotkey.hide")
        if defaults.integer(forKey: "pet.hotkeys.schema") < 2 {
            let previous = defaults.object(forKey: "pet.globalHotkeys") as? Bool
            let upgrading = previous != false && !passHotkey.assigned && !hideHotkey.assigned &&
                (previous == true || defaults.object(forKey: DesktopFlag.lockClickThrough.rawValue) != nil || defaults.object(forKey: DesktopFlag.hoverChrome.rawValue) != nil)
            if upgrading {
                // Existing installs previously defaulted to ⌥⌘D / ⌥⌘H. Keep the intent, but do not hijack system shortcuts.
                let mods = Safety.macOption | Safety.macCommand
                passHotkey = .binding(key: 68, modifiers: mods)
                hideHotkey = .binding(key: 72, modifiers: mods)
            }
            saveHotkeys()
        }
    }

    func saveHotkeys() {
        let defaults = PetRuntime.defaults
        func write(_ prefix: String, _ chord: HotkeyChord) {
            defaults.set(chord.assigned, forKey: prefix + ".assigned")
            defaults.set(Int(chord.key), forKey: prefix + ".key")
            defaults.set(Int(chord.modifiers), forKey: prefix + ".mods")
        }
        write("pet.hotkey.pass", passHotkey)
        write("pet.hotkey.hide", hideHotkey)
        defaults.set(globalHotkeysEnabled, forKey: "pet.globalHotkeys")
        defaults.set(2, forKey: "pet.hotkeys.schema")
    }

    @objc func assignPassHotkey() { assignHotkey(pass: true) }
    @objc func assignHideHotkey() { assignHotkey(pass: false) }
    @objc func clearHotkeys() {
        passHotkey = HotkeyChord()
        hideHotkey = HotkeyChord()
        saveHotkeys()
        unregisterGlobalHotkeys()
        hotkeyNotice = ""
        hoverBar?.refreshToolTips()
        syncMenu()
    }

    func assignHotkey(pass: Bool) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = pass ? "設定穿透快捷鍵" : "設定收起快捷鍵"
        alert.informativeText = "請按下新的快捷鍵（需包含修飾鍵）。Esc 取消。不可使用 ⌥⌘D、⌥⌘H 等系統組合。"
        alert.addButton(withTitle: "取消")
        var captured: HotkeyChord?
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { NSApp.stopModal(withCode: .alertFirstButtonReturn); return nil }
            var mods: UInt32 = 0
            if event.modifierFlags.contains(.control) { mods |= Safety.macControl }
            if event.modifierFlags.contains(.option) { mods |= Safety.macOption }
            if event.modifierFlags.contains(.shift) { mods |= Safety.macShift }
            if event.modifierFlags.contains(.command) { mods |= Safety.macCommand }
            guard mods != 0, let chars = event.charactersIgnoringModifiers?.uppercased(), let scalar = chars.unicodeScalars.first else { return nil }
            let chord = HotkeyChord.binding(key: scalar.value, modifiers: mods)
            // A different layout or a keypad key must never claim another key.
            if chars.unicodeScalars.count == 1 && chord.virtualKey == UInt32(event.keyCode) {
                captured = chord
            } else {
                alert.informativeText = "無法辨識這個按鍵，請換一組快捷鍵。按 Esc 取消。"
                return nil
            }
            NSApp.stopModal(withCode: .alertSecondButtonReturn)
            return nil
        }
        _ = alert.runModal()
        if let monitor { NSEvent.removeMonitor(monitor) }
        guard let chord = captured else { return }
        if !installHotkey(chord, pass: pass) {
            showHint(hotkeyNotice, glyph: .info, seconds: 4)
        }
        syncMenu()
    }

    private static let hotkeySignature: OSType = 0x44525133 // DRQ3

    private func ensureHotkeyHandler() -> Bool {
        if hotkeys.hotKeyHandlerRef != nil { return true }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, userData -> OSStatus in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hkID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            guard status == noErr else { return status }
            guard hkID.signature == Companion3D.hotkeySignature else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<Companion3D>.fromOpaque(userData).takeUnretainedValue()
            let id = hkID.id
            DispatchQueue.main.async {
                if id == owner.hotkeys.passID { owner.hotkeyTogglePassThrough() }
                else if id == owner.hotkeys.hideID { owner.hotkeyToggleHide() }
            }
            return noErr
        }
        let target = GetApplicationEventTarget()
        let err = InstallEventHandler(target, callback, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &hotkeys.hotKeyHandlerRef)
        guard err == noErr else {
            hotkeyNotice = "無法安裝快捷鍵處理常式（\(err)）。"
            return false
        }
        return true
    }

    // Acquire a replacement before releasing the working binding. Only the
    // affected action changes, including when a different app owns the new key.
    func installHotkey(_ candidate: HotkeyChord, pass: Bool, persist: Bool = true) -> Bool {
        let current = pass ? passHotkey : hideHotkey
        let other = pass ? hideHotkey : passHotkey
        var chord = candidate
        guard chord.assigned, let code = chord.virtualKey, (1...15).contains(chord.modifiers) else {
            hotkeyNotice = "快捷鍵無效，請重新指定含修飾鍵的組合。"
            return false
        }
        if chord.systemConflict {
            hotkeyNotice = "\(chord.label) 與系統快捷鍵衝突，請重新指定。"
            return false
        }
        if other.registered && other.virtualKey == code && other.modifiers == chord.modifiers {
            hotkeyNotice = "\(chord.label) 已用於另一個操作，請選用不同的快捷鍵。"
            return false
        }
        hotkeyNotice = ""
        if current.registered && current.virtualKey == code && current.modifiers == chord.modifiers { return true }
        guard ensureHotkeyHandler() else { return false }
        hotkeys.nextHotkeyID &+= 1
        var created: EventHotKeyRef?
        let status = RegisterEventHotKey(code, chord.carbonModifiers,
            EventHotKeyID(signature: Self.hotkeySignature, id: hotkeys.nextHotkeyID),
            GetApplicationEventTarget(), 0, &created)
        guard status == noErr, let created else {
            hotkeyNotice = "\(chord.label) 註冊失敗（\(status)），可能已被占用。"
            return false
        }
        if let old = pass ? hotkeys.passHotKeyRef : hotkeys.hideHotKeyRef { UnregisterEventHotKey(old) }
        chord.registered = true
        chord.conflict = false
        if pass {
            hotkeys.passHotKeyRef = created
            hotkeys.passID = hotkeys.nextHotkeyID
            passHotkey = chord
        } else {
            hotkeys.hideHotKeyRef = created
            hotkeys.hideID = hotkeys.nextHotkeyID
            hideHotkey = chord
        }
        if persist { saveHotkeys() }
        hoverBar?.refreshToolTips()
        return true
    }

    func registerGlobalHotkeys() {
        unregisterGlobalHotkeys()
        hotkeyNotice = ""
        guard !testing else { return }
        var notices = [String]()
        for pass in [true, false] {
            let chord = pass ? passHotkey : hideHotkey
            guard chord.assigned else { continue }
            if !installHotkey(chord, pass: pass, persist: false) {
                if pass { passHotkey.conflict = chord.systemConflict }
                else { hideHotkey.conflict = chord.systemConflict }
                notices.append(hotkeyNotice)
            }
        }
        hotkeyNotice = notices.joined(separator: " ")
        if PetRuntime.defaults.bool(forKey: "pet.globalHotkeys") != globalHotkeysEnabled {
            PetRuntime.defaults.set(globalHotkeysEnabled, forKey: "pet.globalHotkeys")
        }
    }

    func unregisterGlobalHotkeys() {
        passHotkey.registered = false
        hideHotkey.registered = false
        hotkeys.unregister()
    }

    func hotkeyTogglePassThrough() {
        if temporaryUntil != nil { endTemporaryPass() }
        else { toggleLockClickThrough() }
    }

    func hotkeyToggleHide() {
        if snoozeUntil != nil {
            toggleSnooze()
        } else {
            snoozeUntil = Date.distantFuture
            refreshActivity()
        }
    }

}
