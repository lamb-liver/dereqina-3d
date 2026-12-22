import Carbon.HIToolbox

// Exercise preferences in a separate domain, including pre-schema installs.
func checkStartup() {
    func boot() {
        p.loadHotkeys()
        p.registerGlobalHotkeys()
    }
    boot()
    check(!p.passHotkey.assigned && !p.hideHotkey.assigned && !p.globalHotkeysEnabled, "clean install")
    for enabled in [false, true] {
        prefs.removePersistentDomain(forName: domain)
        prefs.set(enabled, forKey: "pet.globalHotkeys")
        prefs.set(false, forKey: "pet.hoverChrome")
        for _ in 0..<2 {
            boot()
            check(!p.globalHotkeysEnabled && p.passHotkey.conflict == enabled &&
                  p.hideHotkey.conflict == enabled, "old preferences survive upgrade and restart")
            if enabled {
                check(p.hotkeyNotice.contains("⌥⌘D") && p.hotkeyNotice.contains("⌥⌘H") &&
                      !menu("⌥⌘D") && !menu("⌥⌘H"), "both conflicts explained, neither advertised")
            }
        }
    }
    p.clearHotkeys()
    for (key, mods) in [(-1, 8), (65, -1), (65, 0), (65, 16), (Int.max, 8)] {
        prefs.set(true, forKey: "pet.hotkey.pass.assigned")
        prefs.set(key, forKey: "pet.hotkey.pass.key")
        prefs.set(mods, forKey: "pet.hotkey.pass.mods")
        boot()
        check(!p.globalHotkeysEnabled && !p.hotkeyNotice.isEmpty, "invalid shortcut never owns a key")
    }
    p.clearHotkeys()
    print("PASS fresh, disabled, legacy conflict, two restarts and invalid shortcuts")

    // A real, short-lived Carbon reservation forces a registration failure.
    // Send no keys and leave existing system/user bindings alone.
    func reserve(_ chord: HotkeyChord) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        guard let code = chord.virtualKey, !chord.systemConflict,
              RegisterEventHotKey(code, chord.carbonModifiers, EventHotKeyID(signature: 1, id: code + 1),
                                  GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
        return ref
    }
    var candidates = [HotkeyChord]()
    for key in "KJPLBNV".unicodeScalars {
        let chord = HotkeyChord.binding(key: key.value, modifiers: 15)
        if let ref = reserve(chord) {
            UnregisterEventHotKey(ref)
            candidates.append(chord)
        }
        if candidates.count == 3 { break }
    }
    check(candidates.count == 3, "need three unused test chords")
    let a = candidates[0], b = candidates[1], busy = candidates[2]
    let occupied = reserve(busy)!
    check(p.installHotkey(a, pass: true) && p.installHotkey(b, pass: false), "register both")
    check(prefs.bool(forKey: "pet.globalHotkeys"), "record only successful registration")
    check(!p.installHotkey(b, pass: true) && p.hotkeyNotice.contains("另一個"), "duplicate action rejected")
    check(!p.installHotkey(busy, pass: true) && p.hotkeyNotice.contains("註冊失敗"), "Carbon collision")
    check(!p.installHotkey(.binding(key: 68, modifiers: 3), pass: false), "system collision")
    check(p.passHotkey.registered && p.hideHotkey.registered && menu(a.label) && menu(b.label) &&
          !menu(busy.label), "failed edits preserve working shortcuts")
    p.unregisterGlobalHotkeys()
    check(!p.globalHotkeysEnabled && !menu(a.label) && !menu(b.label), "unregister updates menus")
    boot()
    check(menu(a.label) && menu(b.label), "failed edits never overwrite saved keys")
    UnregisterEventHotKey(occupied)
    check(p.installHotkey(busy, pass: true) && menu(busy.label) && !menu(a.label), "successful replacement")
    let released = reserve(a)
    check(released != nil, "old binding released immediately")
    if let released { UnregisterEventHotKey(released) }
    p.clearHotkeys()
    boot()
    check(!p.passHotkey.assigned && !p.hideHotkey.assigned && !p.globalHotkeysEnabled &&
          !prefs.bool(forKey: "pet.globalHotkeys"), "clear survives restart")
    check(p.installHotkey(busy, pass: false) && p.installHotkey(b, pass: true), "cleared keys available again")
    p.setupDiscoverabilityChrome()
    for panel in [p.panel!, p.closePanel!, p.hoverPanel!, p.hintPanel!] { panel.orderFrontRegardless() }
    p.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    check(!p.panel.isVisible && !p.closePanel.isVisible && p.hoverPanel?.isVisible == false &&
          p.hintPanel?.isVisible == false && !p.globalHotkeysEnabled, "quit withdraws panels and bindings")
    for key in [busy,b] {
        let ref = reserve(key)
        check(ref != nil, "can re-register after termination")
        if let ref { UnregisterEventHotKey(ref) }
    }
    print("PASS Carbon registration, failures, persistence, replacement, clearing and termination")
}
checkStartup()
