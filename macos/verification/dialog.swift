// Opt-in AppKit smoke test. Only operates on this process's mock-account dialog.
func views(_ root: NSView) -> [NSView] {
    [root] + root.subviews.flatMap(views)
}
func verifyPackChanges() {
    let good = p.pack.rootURL
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let previous = p.pack!
    func waitForPack(_ button: String?) {
        let deadline = Date(timeIntervalSinceNow: 15)
        var clicked = false
        let timer = Timer(timeInterval: 0.05, repeats: true) { _ in
            guard let root = NSApp.modalWindow?.contentView else { return }
            guard let button, let control = views(root).compactMap({ $0 as? NSButton }).first(where: { $0.title == button })
            else { fatalError("unexpected pack alert") }
            clicked = true
            control.performClick(nil)
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        while p.packCheck != nil && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        timer.invalidate()
        check(p.packCheck == nil && clicked == (button != nil), "expected pack decision")
    }
    p.checkPack(missing)
    waitForPack("保留目前版本")
    p.checkPack(good)
    waitForPack("取消")
    check(p.pack === previous && prefs.object(forKey:"packPath") == nil, "failure and cancel preserve current pack")
    for _ in 0..<3 {
        weak var old = p.pack
        p.checkPack(good)
        waitForPack("使用此影格包")
        check(old === previous || old == nil, "prior replacement released")
        check(p.pack !== previous && p.pack.specCount == 29 && prefs.string(forKey:"packPath") == good.path,
              "confirmed replacement saved")
    }
    weak var last = p.pack
    p.checkPack(missing)
    p.restoreBuiltInPack()
    waitForPack(nil)
    check(last == nil && p.pack.specCount == 29 && prefs.object(forKey:"packPath") == nil &&
          prefs.object(forKey:"previousPackPath") == nil, "restore supersedes delayed validation")
    prefs.removeObject(forKey:"preferBuiltInPack")
    print("PASS failed, cancelled, repeated and superseded pack changes, release and built-in restore")
}
verifyPackChanges()

var writes = 0
var requests = 0
var cancellations = 0
var denySave = false
var denyDelete = false
var pendingReply: ((Result<ZZZNote, Error>) -> Void)?
let mockStore = EnergySession.Store(read: { _ in fatalError("form read Keychain") },
                                    write: { _,_ in
                                        if denySave { throw PetKeychain.Failure.status(errSecAuthFailed) }
                                        writes += 1
                                    }, remove: { _ in PetKeychain.deletionResult(denyDelete ? errSecAuthFailed : errSecSuccess) })
let demo = EnergySession(defaults:prefs, store:mockStore, fetch:{ _,_,_,_,reply in
    check(pendingReply == nil,"one request at a time")
    requests += 1
    pendingReply = reply
    return { cancellations += 1 }
})
let form = Companion3D(energy:demo)
form.panel = p.panel
form.closePanel = p.closePanel
form.pack = p.pack
let sample = ZZZNote(current:93,max:240)
for scenario in ["close", "test", "cancel", "save"] {
    let before = requests
    var step = 0
    let start = Date()
    let timer = Timer(timeInterval:0.15,repeats:true) { _ in
        check(Date().timeIntervalSince(start)<8,"verification did not finish")
        guard let content = NSApp.modalWindow?.contentView else { return }
        let all = views(content)
        let buttons = all.compactMap { $0 as? NSButton }
        guard let save = buttons.first(where: { $0.title == "驗證並連動" }) else { return }
        if step == 0 {
            check(requests == before, "opening the form sends nothing")
            let labels = all.compactMap { ($0 as? NSTextField)?.stringValue }
            check(labels.contains { $0.contains("帳號風險") && $0.contains("sg-act-public-api.hoyolab.com") &&
                $0.contains("ltuid_v2") && $0.contains("ltoken_v2") }, "notice visible before sending")
            if scenario == "close" {
                buttons.first(where: { $0.title == "取消" })?.performClick(nil)
                return
            }
            let fields = all.compactMap { $0 as? NSTextField }.filter { $0.isEditable }
            check(fields.count==3 && fields.filter { $0 is NSSecureTextField }.count == 2,"two masked credential fields")
            for field in fields {
                check(field.stringValue.isEmpty,"no prefilling")
                field.stringValue = field.placeholderString=="ltoken_v2" ? "mock" : (field.placeholderString=="ltuid_v2" ? "123" : "1300000000")
            }
            step = 1
            let submit = scenario == "test" ? buttons.first { $0.title == "測試連線" } : save
            submit?.performClick(nil)
        } else if let reply = pendingReply {
            check(!save.isEnabled,"disable repeated submit")
            if scenario == "test" {
                pendingReply = nil
                reply(.success(sample))
                check(save.isEnabled && writes == 0 && !demo.linked, "test does not link")
                buttons.first(where: { $0.title == "取消" })?.performClick(nil)
            } else if scenario == "cancel" {
                buttons.first(where: { $0.title == "取消" })?.performClick(nil)
            } else {
                pendingReply = nil
                if step == 1 {
                    step = 2
                    reply(.failure(ZZZNoteError.notLoggedIn))
                    check(writes==0 && save.isEnabled,"invalid input not saved")
                    save.performClick(nil)
                } else if step == 2 {
                    denySave = true
                    reply(.success(sample))
                    let messages = all.compactMap { ($0 as? NSTextField)?.stringValue }
                    check(messages.contains { $0.contains("HoYoLAB 驗證成功") && $0.contains("鑰匙圈未授權") },
                          "distinguish Mac denial from HoYoLAB rejection")
                    check(!demo.linked && writes == 0 && save.isEnabled, "no change on denied save")
                    denySave = false
                    step = 3
                    save.performClick(nil)
                } else {
                    reply(.success(sample))
                }
            }
        }
    }
    RunLoop.main.add(timer, forMode:.modalPanel)
    form.setupHoYoLAB()
    timer.invalidate()
    check((demo.updated != nil) == (scenario == "save"), "only a saved account activates synchronization")
    if scenario == "close" || scenario == "test" {
        check(requests == before + (scenario == "test" ? 1 : 0) && cancellations == 0, "exact request count")
    } else if scenario == "cancel" {
        check(cancellations == 1 && requests == before + 1,"cancel pending task once")
        pendingReply?(.success(sample))
        pendingReply?(.failure(ZZZNoteError.network))
        pendingReply = nil
        check(!demo.linked && writes==0,"no save after cancel")
    } else {
        check(demo.linked && demo.snapshot?.current==93 && writes==1 && pendingReply==nil &&
              cancellations == 1 && requests == before + 3, "save verified exactly once")
    }
}
print("PASS live AppKit mock-account form, cancellation, rejected request, denied keychain write, verified save")


func verifyAccountControls() {
    let ui = SettingsWindowController(companion:form)
    form.settingsWindow = ui
    let tabs = ui.window!.contentView as! NSTabView
    tabs.selectTabViewItem(at:4)
    let page = tabs.tabViewItem(at:4).view!
    func controls() -> [NSButton] { views(page).compactMap { $0 as? NSButton } }
    func checkFit() {
        tabs.layoutSubtreeIfNeeded()
        let stack = page.subviews.compactMap { $0 as? NSStackView }.first!
        check(page.bounds.contains(stack.frame), "account and sync controls fit")
    }
    func choose(_ title: String) {
        let answer = Timer(timeInterval:0.08,repeats:true) { timer in
            guard let content = NSApp.modalWindow?.contentView else { return }
            timer.invalidate()
            let all = views(content)
            let labels = all.compactMap { ($0 as? NSTextField)?.stringValue }.joined()
            check(labels.contains(demo.maskedRole) && !labels.contains(demo.role),"masked confirmation")
            let button = all.compactMap { $0 as? NSButton }.first { $0.title == title }!
            button.performClick(nil)
        }
        RunLoop.main.add(answer,forMode:.modalPanel)
        controls().first { $0.title == demo.unlinkTitle }!.performClick(nil)
        answer.invalidate()
    }
    let count = requests
    checkFit()
    check(!controls().contains { $0.title == "連動絕區零電量…" }, "no form when linked")
    let statusMenu = NSMenu()
    form.populate(statusMenu,context:false)
    let menu = statusMenu.item(withTitle:"絕區零電量")!.submenu!
    check(menu.item(withTitle:"更改 HoYoLAB 連動…") == nil && menu.item(withTitle:demo.unlinkTitle) != nil,
          "menu permits unlink only")
    choose("取消")
    check(demo.linked && demo.snapshot?.current == 93 && requests == count,"cancel keeps account")
    controls().first { $0.title == "完全離線" }!.performClick(nil)
    checkFit()
    check(demo.offline && form.hoyolabTimer == nil && !controls().first { $0.title == demo.retryTitle }!.isEnabled,
          "offline disables manual refresh and timer")
    let offlineMenu = NSMenu()
    form.populate(offlineMenu, context: false)
    check(offlineMenu.item(withTitle: "絕區零電量")?.submenu?.item(withTitle: demo.retryTitle)?.isEnabled == false,
          "offline disables refresh in both settings and menu")
    form.refreshHoYoLABFromMenu()
    form.hoyolabTick()
    check(requests == count && demo.statusLine().contains("上次同步"),"offline retains snapshot")
    denyDelete = true
    choose("解除並清除")
    check(!demo.linked && demo.needsCleanup && demo.snapshot == nil && !controls().contains { $0.title == "連動絕區零電量…" },
          "partial removal prevents linking")
    denyDelete = false
    controls().first { $0.title == "重試清除鑰匙圈資料…" }!.performClick(nil)
    check(!demo.needsCleanup && !controls().first { $0.title == "連動絕區零電量…" }!.isEnabled,
          "cleanup succeeds offline, form still disabled")
    controls().first { $0.title == "完全離線" }!.performClick(nil)
    check(demo.canLink && requests == count && writes == 1,"fresh link available after explicit removal")
    checkFit()
    print("PASS single-account menu, masked confirmation, cancel, offline and retry controls")
}
verifyAccountControls()

// Build the real settings controls without activating or registering login items.
p.loginKind = .failed
p.loginItemError = "mock login error"
p.passHotkey = HotkeyChord(assigned:true, conflict:true, label:"⌥⌘D")
p.hideHotkey = HotkeyChord(assigned:true, conflict:true, label:"⌥⌘H")
p.hotkeyNotice = "與系統衝突的快捷鍵未啟用，請到「設定 → 一般」重新指定。"
let settings = SettingsWindowController(companion: p)
p.settingsWindow = settings
let tabs = settings.window!.contentView as! NSTabView
check(tabs.tabViewItems.map { $0.label } == ["一般", "外觀", "行為", "桌面", "提醒", "支援"], "settings sections")
let support = tabs.tabViewItem(at: 5).view!
let versionLine = views(support).compactMap { $0 as? NSTextField }.first {
    $0.stringValue == Product.bundleVersionLabel()
}
check(versionLine?.isSelectable == true && versionLine?.isEditable == false,
      "support version can be copied without editing")
for item in tabs.tabViewItems {
    tabs.selectTabViewItem(item)
    tabs.layoutSubtreeIfNeeded()
    let page = item.view!
    let stack = page.subviews.compactMap { $0 as? NSStackView }.first!
    check(!stack.arrangedSubviews.isEmpty && page.bounds.contains(stack.frame), "settings contents fit: " + item.label)
}
func verifyMotionNotice() {
    let changes = NotificationCenter()
    p.observeMotionChanges(in: changes)
    tabs.selectTabViewItem(at:1)
    let page = tabs.tabViewItem(at:1).view!
    let size = views(page).compactMap { $0 as? NSTextField }.first { $0.isEditable }!
    let toggle = views(page).compactMap { $0 as? NSButton }.first { $0.title == "減少動態效果" }!
    let saved = size.stringValue
    size.stringValue = "160"
    for reduced in [true,false] {
        PetRuntime.systemReduceMotion = { reduced }
        changes.post(name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
        tabs.layoutSubtreeIfNeeded()
        let visible = views(page).contains { !$0.isHidden && ($0 as? NSTextField)?.stringValue == "macOS 已開啟減少動態效果。" }
        check(visible == reduced && toggle.state == .off && p.reduceMotionPreference != true,
              "system motion notice leaves user preference unchanged")
        check(views(page).contains { $0 === size } && size.stringValue == "160", "preserve size edit")
    }
    size.stringValue = saved
    print("PASS live motion notice preserves checkbox and width field")
}
verifyMotionNotice()
let general = views(tabs.tabViewItem(at:0).view!)
let labels = general.compactMap { ($0 as? NSTextField)?.stringValue }
check(labels.filter { $0.contains("mock login error") }.count == 1, "single login error")
let shortcuts = general.compactMap { ($0 as? NSButton)?.title }
check(shortcuts.filter { $0.contains("與系統衝突") }.count == 2, "both conflict states visible")
func verifyLoginStatus() {
    tabs.selectTabViewItem(at: 0)
    let page = tabs.tabViewItem(at: 0).view!
    let button = general.compactMap { $0 as? NSButton }.first { $0.title == "登入時啟動" }!
    let notice = general.compactMap { $0 as? NSTextField }.first { $0.stringValue.hasPrefix("登入項目：") }!
    let long = String(repeating: "無法修改登入項目", count: 35)
    p.refreshLoginItemStatus(.enabled, changeError: long)
    p.refreshLoginItemStatus(.enabled)
    tabs.layoutSubtreeIfNeeded()
    check(button.state == .on && notice.toolTip?.contains(long) == true &&
          page.bounds.contains(page.subviews.first!.frame), "failed disable retains state and readable error")
    p.refreshLoginItemStatus(.requiresApproval)
    check(button.state == .off && notice.stringValue == "登入項目：待系統批准", "external approval clears error")
    p.refreshLoginItemStatus(.notFound)
    check(notice.stringValue.contains("失敗") && notice.stringValue.contains("系統設定"), "missing login item recovery")
    p.refreshLoginItemStatus(.notRegistered)
    check(button.state == .off && notice.stringValue == "登入項目：未啟用", "login item revoked")
    p.refreshLoginItemStatus(.enabled)
    check(button.state == .on && notice.stringValue == "登入項目：已啟用", "login item enabled")
    print("PASS simulated login service states, retained failure and long error layout")
}
verifyLoginStatus()
p.passHotkey = HotkeyChord(assigned:true, registered:true, label:"⌃⇧P")
p.hideHotkey = HotkeyChord(assigned:true, registered:false, label:"⌃⇧H")
p.hotkeyNotice = ""
settings.reload()
let updatedGeneral = views(tabs.tabViewItem(at:0).view!)
let updatedShortcuts = updatedGeneral.compactMap { ($0 as? NSButton)?.title }
check(updatedShortcuts.contains { $0.contains("⌃⇧P · 已啟用") } &&
      updatedShortcuts.contains { $0.contains("⌃⇧H · 未註冊") }, "active and unavailable shortcuts differ")
check(!updatedGeneral.contains { ($0 as? NSTextField)?.stringValue.contains("mock login error") == true },
      "login error disappears after refresh")
p.passHotkey = HotkeyChord()
p.hideHotkey = HotkeyChord()
p.loginKind = .disabled
settings.reload()
print("PASS six settings sections, layout, single login error and independent shortcut states")
func modePopup() -> NSPopUpButton? {
    let behavior = tabs.tabViewItems.first { $0.label == "行為" }!
    return views(behavior.view!).compactMap { $0 as? NSPopUpButton }.first {
        $0.itemTitles == CompanionMode.allCases.map { $0.title }
    }
}
for mode in CompanionMode.allCases {
    guard let popup = modePopup() else { fatalError("missing mode control") }
    popup.selectItem(withTitle: mode.title)
    check(popup.sendAction(popup.action, to: popup.target), "mode action")
    let choices = p.contextMenu().item(withTitle: "陪伴模式")?.submenu
    check(p.mode == mode && choices?.item(withTitle:mode.title)?.state == .on, "mode setting and context menu agree")
}
let barMenu = NSMenu()
p.populate(barMenu,context:false)
check(barMenu.item(withTitle:"提醒")?.submenu != nil && barMenu.item(withTitle:"絕區零電量")?.submenu != nil,
      "direct reminder and energy menus")
let freeMode = barMenu.item(withTitle:"陪伴模式")!.submenu!.item(withTitle:CompanionMode.free.title)!
p.selectMode(freeMode)
check(modePopup()?.title == CompanionMode.free.title, "menu change updates open settings")
func verifyLiveBehavior() {
    tabs.selectTabViewItem(at:2)
    let page = tabs.tabViewItem(at:2).view!
    let toggle = views(page).compactMap { $0 as? NSButton }.first { $0.title == "自主小動作" }!
    func text() -> String {
        tabs.layoutSubtreeIfNeeded()
        return views(page).compactMap { ($0 as? NSTextField).flatMap { $0.isHidden ? nil : $0.stringValue } }.joined(separator:" ")
    }
    p.lowPowerMode = true
    p.onBatteryPower = false
    p.syncMenu()
    check(text().contains("macOS 低耗電模式") && !text().contains("使用電池"),
          "low power on AC is not battery saver")
    p.batterySaverEnabled = true
    p.onBatteryPower = true
    p.setMode(.quiet)
    let end = Date(timeIntervalSinceNow:600)
    p.startTemporaryPass(until:end)
    p.applyForegroundRule(.quiet, name:"Test")
    p.toggleReduceMotion()
    let combined = text()
    for reason in ["低耗電模式","使用電池","安靜陪伴","計時穿透","App 規則穿透","減少動態效果"] {
        check(combined.contains(reason), "visible pause reason: " + reason)
    }
    let stack = page.subviews.compactMap { $0 as? NSStackView }.first!
    check(page.bounds.contains(stack.frame) && stack.arrangedSubviews.allSatisfy {
        $0.isHidden || stack.bounds.contains($0.alignmentRect(forFrame:$0.frame))
    }, "combined reasons fit behavior page")
    p.toggleReduceMotion()
    p.expirePass(at:end)
    check(!text().contains("計時穿透") && text().contains("App 規則穿透"), "timer leaves rule in effect")
    p.lowPowerMode = false
    p.onBatteryPower = false
    p.applyForegroundRule(.automatic,name:nil)
    check(text().contains("安靜陪伴") && !text().contains("使用電池") && !text().contains("低耗電模式") &&
          !text().contains("App 規則穿透"), "quiet preference remains after other sources clear")
    p.setMode(.free)
    check(toggle.state == .on && views(page).contains { $0 === toggle } && !text().contains("暫停自主動作"),
          "all pauses clear without rebuilding controls")
    print("PASS live behavior reasons, separate power sources, overlapping passes and preference retention")
}
verifyLiveBehavior()
func verifyMenuAndPlacement() {
    p.move(to: display, fraction: 0.5)
    func menus() -> [NSMenu] {
        let status = NSMenu()
        p.populate(status, context: false)
        return [status, p.contextMenu()]
    }
    for hidden in [true, false] {
        p.snoozeUntil = hidden ? Date.distantFuture : nil
        for menu in menus() {
            let visibility = menu.items.filter { $0.keyEquivalent == "h" }
            check(visibility.count == 1 && visibility.first?.title == (hidden ? "顯示角色" : "立即收起"),
                  "single visibility command in both menus")
            check((menu.item(withTitle: "大小與位置") == nil) == hidden, "hide unusable placement commands")
        }
    }
    p.startTemporaryPass(until: Date(timeIntervalSinceNow: 600))
    p.applyForegroundRule(.quiet, name: "Test")
    for menu in menus() {
        check(menu.item(withTitle: "結束計時穿透")?.keyEquivalent == "p", "explicit temporary pass command")
    }
    let stop = menus()[0].item(withTitle: "結束計時穿透")!
    check(NSApp.sendAction(stop.action!, to: stop.target, from: stop) && p.temporaryUntil == nil &&
          !p.lockClickThrough && p.passThrough, "cancel only the timer")
    p.applyForegroundRule(.automatic, name: nil)
    tabs.selectTabViewItem(at: 1)
    let page = tabs.tabViewItem(at: 1).view!
    let field = views(page).compactMap { $0 as? NSTextField }.first { $0.isEditable }!
    let stepper = views(page).compactMap { $0 as? NSStepper }.first!
    for width in [108, 216] {
        p.requestWidth(width)
        check(field.integerValue == width && stepper.integerValue == width, "live menu-to-settings width")
        for menu in menus() {
            let sizes = menu.item(withTitle: "大小與位置")!.submenu!
            check(sizes.item(withTitle: "縮小 1 pt")?.isEnabled == (width > 108) &&
                  sizes.item(withTitle: "放大 1 pt")?.isEnabled == (width < 216), "disable steps at limits")
        }
    }
    let liveSizes = menus()[0].item(withTitle: "大小與位置")!.submenu!
    let control = liveSizes.items.first!.view as! WidthControl
    for value in [108, 145, 216] {
        control.slider.integerValue = value
        control.slide(control.slider)
        let checked = liveSizes.items.filter { $0.action == #selector(Companion3D.changeSize(_:)) && $0.state == .on }
        check(checked.map { PetSizes.presets[$0.tag] } == PetSizes.presets.filter { $0 == value } &&
              liveSizes.item(withTitle: "放大 1 pt")?.isEnabled == (value < 216) &&
              liveSizes.item(withTitle: "縮小 1 pt")?.isEnabled == (value > 108) &&
              field.integerValue == value, "slider updates checks and limits without reopening menu")
    }
    p.grab(CGPoint(x: p.panel.frame.midX, y: p.panel.frame.midY))
    p.requestWidth(179)
    check(field.stringValue == "179" && p.widthPt == 216, "pending size rather than stale value")
    check(settings.window!.makeFirstResponder(field), "focus width field")
    guard let editor = field.currentEditor() as? NSTextView else { fatalError("missing width field editor") }
    for delta in [1, 1, -1] {
        let command = delta > 0 ? #selector(NSResponder.moveUp(_:)) : #selector(NSResponder.moveDown(_:))
        let expected = p.selectedWidth + delta
        check(settings.control(field, textView: editor, doCommandBy: command) &&
              editor.string == String(expected) && stepper.integerValue == expected &&
              field.currentEditor() === editor, "keyboard keeps editor and accumulates pending width")
    }
    settings.window!.makeFirstResponder(nil)
    p.move(to: display, fraction: 0.5)
    check(p.widthPt == 180 && field.integerValue == 180, "pending width applied")
    field.stringValue = "x"
    settings.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: field))
    check(field.integerValue == 180, "restore invalid entry")
    let desktop = views(tabs.tabViewItem(at: 3).view!)
    let screens = desktop.compactMap { $0 as? NSButton }.filter { $0.identifier != nil && $0.toolTip != nil }
    check(!screens.isEmpty && screens.contains { $0.title.contains("（目前）") }, "current display marked")
    check(desktop.compactMap { $0 as? NSPopUpButton }.first?.isEnabled == false, "empty rule picker disabled")
    p.shielded = true
    p.syncMenu()
    check(!field.isEnabled && !stepper.isEnabled && screens.allSatisfy { !$0.isEnabled }, "disable during avoidance")
    p.shielded = false
    p.syncMenu()
    check(field.isEnabled && stepper.isEnabled && screens.contains { $0.isEnabled }, "enable after avoidance")
    p.rememberPosition()
    let originalScreens = PetRuntime.screens
    PetRuntime.screens = { [] }
    let sizes = p.contextMenu().item(withTitle: "大小與位置")!.submenu!
    check(sizes.item(withTitle: "回到固定位置")?.isEnabled == false, "disable recall when screen missing")
    PetRuntime.screens = originalScreens
    p.forgetPosition()
    p.requestWidth(144)
    print("PASS menu parity, timed pass, width limits, keyboard editing, display and avoidance controls")
}
verifyMenuAndPlacement()
p.settingsWindow = nil
print("PASS settings, three companion modes, menu state and reminder shortcuts")

// Exercise the actual replacement alert, retaining the original on cancellation.
p.remindRest25()
let originalReminder = p.activeReminder
for replace in [false,true] {
    let start = Date()
    let timer = Timer(timeInterval:0.1,repeats:true) { _ in
        check(Date().timeIntervalSince(start) < 5, "replacement alert appeared")
        guard let root = NSApp.modalWindow?.contentView else { return }
        let all = views(root)
        let labels = all.compactMap { ($0 as? NSTextField)?.stringValue }
        check(labels.contains { $0.contains("喝口水") && $0.contains("休息一下") &&
            $0.contains(originalReminder!.targetClock) }, "replacement shows both reminders and original time")
        let target = replace ? "取代" : "取消"
        all.compactMap { $0 as? NSButton }.first { $0.title == target }?.performClick(nil)
    }
    RunLoop.main.add(timer, forMode: .modalPanel)
    p.remindWater45()
    timer.invalidate()
    if replace {
        check(p.activeReminder?.kind == .water && LocalReminder.load(prefs)?.kind == .water, "confirmed replacement saved")
    } else {
        check(p.activeReminder == originalReminder && LocalReminder.load(prefs)?.kind == .rest, "cancel retains first deadline")
    }
}
p.cancelReminder()
print("PASS reminder replacement, confirmation and cancellation in AppKit")

let manual = ManualEnergyInput()
for value in ["", "-1", "x", "240", "241", "239", "0"] {
    manual.field.stringValue = value
    NotificationCenter.default.post(name:NSControl.textDidChangeNotification, object:manual.field)
    let valid = value == "239" || value == "0"
    check((manual.reminder != nil) == valid && manual.field.stringValue == value, "inline energy validation")
    if let due = manual.reminder {
        let expected = value == "239" ? 360.0 : 86400.0
        check(abs(due.fireAt.timeIntervalSinceNow - expected) < 2, "deadline follows entered energy")
        let labels = views(manual).compactMap { ($0 as? NSTextField)?.stringValue }
        check(labels.contains { $0.contains("輸入時間") && $0.contains(due.targetClock) }, "visible deadline")
    }
}
print("PASS corrected manual energy, input time, 6 minutes and next day")

p.setMode(.stay)
p.togglePin()
p.toggleLockClickThrough()
p.toggleFollowAllSpaces()
p.toggleSeekSill()
p.toggleHoverChrome()
p.toggleReduceMotion()
p.toggleLife()
p.toggleStrokes()
p.toggleResponses()
p.toggleFreeRoamDesktop()
p.toggleAvoidFullscreen()
p.toggleBatterySaver()
p.timer?.invalidate()
let reopened = Companion3D()
reopened.loadPreferences(prefs)
check(reopened.mode == .stay && !reopened.pinned && reopened.lockClickThrough && !reopened.followAllSpaces,
      "mode, pin, pass and Spaces survive reloading settings")
check(reopened.approachCursor && !reopened.seekSill && !reopened.hoverChromeEnabled &&
      reopened.reduceMotionPreference == true, "independent behavior and appearance settings")
check(!reopened.lifeEnabled && !reopened.strokesEnabled && !reopened.responsive &&
      reopened.freeRoamDesktop && !reopened.avoidFullscreen && !reopened.batterySaverEnabled, "behavior and desktop switches survive reload")
print("PASS controller actions persist through startup preference reader")

// A menu action must retain its app even when activation changes the frontmost process.
let rules = Companion3D()
let longName = String(repeating: "測試程式", count: 30)
prefs.set(["test.first": "hide", "test.last": "hide", longName + "1": "hide", longName + "2": "hide"], forKey:"appRules.v1")
rules.loadPreferences(prefs)
rules.shielded = true
rules.applyForegroundRule(.hide, name:"Target", identifier:"test.last")
let ruleMenu = NSMenu()
rules.populate(ruleMenu, context:false)
let edit = ruleMenu.item(withTitle:"編輯此規則…")!
rules.applyForegroundRule(.automatic, name:nil)
check(edit.representedObject as? String == "test.last", "menu remembers selected app")
check(NSApp.sendAction(edit.action!, to:edit.target, from:edit), "edit active rule")
let desktop = (rules.settingsWindow!.window!.contentView as! NSTabView).selectedTabViewItem!
check(desktop.label == "桌面" && views(desktop.view!).contains {
    (($0 as? NSPopUpButton)?.selectedItem?.representedObject as? String) == "test.last"
}, "select matching app, not alphabetically first")
let rulePicker = views(desktop.view!).compactMap { $0 as? NSPopUpButton }.first!
let labelsWithSamePrefix = rulePicker.itemArray.filter { $0.toolTip?.hasPrefix(longName) == true }
check(labelsWithSamePrefix.count == 2 && labelsWithSamePrefix.allSatisfy { $0.title.count < 40 } &&
      Set(labelsWithSamePrefix.compactMap { $0.representedObject as? String }).count == 2,
      "long app names retain distinct targets and full help")
rules.settingsWindow?.close()
print("PASS correct app rule after foreground switch")

func verifyPrivacySwitch() {
    let page = tabs.tabViewItem(at:3)
    tabs.selectTabViewItem(page)
    func button(_ title: String, tab: Int = 3) -> NSButton {
        views(tabs.tabViewItem(at:tab).view!).compactMap { $0 as? NSButton }.first { $0.title == title }!
    }
    p.loadPreferences(prefs)
    settings.reload()
    let rules = p.appRules
    check(!rules.isEmpty && button("純桌面陪伴模式").state == .off, "desktop privacy defaults off")
    button("純桌面陪伴模式").performClick(nil)
    tabs.layoutSubtreeIfNeeded()
    let stack = page.view!.subviews.compactMap { $0 as? NSStackView }.first!
    check(page.view!.bounds.contains(stack.frame) && button("純桌面陪伴模式").state == .on, "privacy controls fit")
    check(p.companionOnly && !button("全螢幕自動避讓").isEnabled && !button("自己找窗沿",tab:2).isEnabled &&
          !views(page.view!).contains { $0 is NSPopUpButton }, "privacy suspends rules and related controls")
    button("純桌面陪伴模式").performClick(nil)
    check(!p.companionOnly && p.appRules == rules && button("全螢幕自動避讓").isEnabled &&
          button("自己找窗沿",tab:2).isEnabled && !p.seekSill && !p.avoidFullscreen,
          "restore saved rules and disabled preferences")
    print("PASS companion-only AppKit switch, desktop layout and preference preservation")
}
verifyPrivacySwitch()

func verifySilentRecovery() {
    let domain = "local.dereqina.test.recovery." + UUID().uuidString
    let isolated = UserDefaults(suiteName:domain)!
    defer { isolated.removePersistentDomain(forName:domain) }
    isolated.set(true, forKey:"pet.hoyolab.enabled")
    isolated.set("1300000000", forKey:"pet.hoyolab.role")
    var saved = [String:String]()
    var reply: ((Result<ZZZNote, Error>) -> Void)?
    let store = EnergySession.Store(read: { key in
        guard let value = saved[key] else { throw PetKeychain.Failure.status(errSecInteractionNotAllowed) }
        return value
    }, write: { _,_ in fatalError("must not overwrite old credentials") },
       insertIfAbsent: { key, value in saved[key] = value },
       remove: { _ in fatalError("must not delete credentials") })
    let session = EnergySession(defaults:isolated,store:store,fetch:{ role,server,id,token,callback in
        check(role=="1300000000" && server=="prod_gf_jp" && id=="123" && token=="mock","locked role")
        reply = callback
        return {}
    })
    let owner = Companion3D(energy:session)
    for cancel in [true,false] {
        let start = Date()
        let timer = Timer(timeInterval:0.15,repeats:true) { _ in
            check(Date().timeIntervalSince(start)<8,"recovery timed out")
            guard let content = NSApp.modalWindow?.contentView else { return }
            let all = views(content)
            let buttons = all.compactMap { $0 as? NSButton }
            if let callback = reply { reply = nil; callback(.success(sample)); return }
            let fields = all.compactMap { $0 as? NSTextField }.filter { $0.isEnabled && $0.isEditable }
            check(fields.count==2 && fields.allSatisfy { $0 is NSSecureTextField && $0.stringValue.isEmpty },
                  "empty secure Cookie fields only")
            check(all.compactMap { $0 as? NSPopUpButton }.allSatisfy { !$0.isEnabled }, "server locked")
            for field in fields { field.stringValue = field.placeholderString=="ltuid_v2" ? "123" : "mock" }
            buttons.first { $0.title == (cancel ? "取消" : "驗證並連動") }?.performClick(nil)
        }
        RunLoop.main.add(timer,forMode:.modalPanel)
        owner.refreshHoYoLABFromMenu()
        timer.invalidate()
        check(cancel ? (session.canRecover && saved.isEmpty) : (session.pause == nil && saved.count == 1),
              "cancel preserves original, save verifies one new item")
    }
    print("PASS silent recovery, locked role, protected Cookie fields, cancel and verified save")
}
verifySilentRecovery()
