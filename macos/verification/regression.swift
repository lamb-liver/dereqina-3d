import Carbon.HIToolbox

func startupChecks() {
    let early = Companion3D()
    check(!early.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false),
          "Finder reopen is handled even before panel creation")
    let mods = Safety.macOption | Safety.macCommand
    for (key, code) in [(49, kVK_ANSI_1), (53, kVK_ANSI_5), (33, kVK_ANSI_1),
                        (32, kVK_Space), (46, kVK_ANSI_Period), (97, kVK_ANSI_A),
                        (NSLeftArrowFunctionKey, kVK_LeftArrow), (NSF12FunctionKey, kVK_F12)] {
        let chord = HotkeyChord.binding(key: UInt32(key), modifiers: mods)
        check(chord.virtualKey == UInt32(code) && chord.label.count > 2, "character maps to intended key")
    }
    check(!Safety.macSystemConflict(key: 49, modifiers: mods) &&
          Safety.macSystemConflict(key: 32, modifiers: mods), "digit and space use distinct codes")
    check(HotkeyChord.binding(key: UInt32.max, modifiers: mods).virtualKey == nil, "no raw code fallback")
    print("PASS early reopen, shortcut mapping and unsupported keys")
}
startupChecks()

func energyTests() throws {
    var credentials = [String:String]()
    var refuseToken = false
    let store = EnergySession.Store(read: { key, _ in credentials[key] ?? "" }, write: { key, value in
        if refuseToken { throw PetKeychain.Failure.invalid }
        credentials[key] = value
    }, remove: { credentials.removeValue(forKey:$0); return Safety.SecretDeleteResult() })
    var responses: [(Result<ZZZNote, Error>) -> Void] = []
    let fetch: EnergySession.Fetch = { _,_,_,_,reply in responses.append(reply); return {} }
    let e = EnergySession(defaults:prefs, store:store, fetch:fetch)
    let controller = Companion3D(energy:e)
    let cache = "pet.hoyolab.snapshot.v2"
    let now = Date()
    func change(_ id:String,server:String="JP") {
        if e.linked { check(e.unlink().ok,"explicit account change") }
        try! e.link(role:id,server:server,id:"123",token:"mock")
        e.refresh()
    }
    func respond(_ value:Int, _ restore:Int? = nil) {
        responses.removeFirst()(.success(ZZZNote(current:value,max:240,restore:restore)))
    }
    change("1")
    respond(71,60840)
    check(e.snapshot?.current == 71,"initial data")
    let detail = e.statusLine()
    check(detail.contains("29%") && detail.contains("後滿（") && detail.contains("已同步"), "percentage and recovery time beside estimate")
    controller.applicationsChanged(Notification(name:NSWorkspace.screensDidSleepNotification))
    controller.refreshHoYoLABFromMenu()
    controller.hoyolabTick()
    check(responses.isEmpty,"no polling while screen sleeps")
    controller.snoozeUntil = .distantFuture
    controller.shielded = true
    controller.applicationsChanged(Notification(name:NSWorkspace.screensDidWakeNotification))
    controller.hoyolabTick()
    check(responses.isEmpty,"no background fetch after hidden wake")
    controller.refreshHoYoLABFromMenu()
    check(responses.count==1,"manual refresh after hidden wake")
    respond(71,60840)
    controller.snoozeUntil = nil
    controller.shielded = false
    controller.updateEnergySchedule()
    let saved = prefs.data(forKey:cache)!
    check(EnergySession(defaults:prefs,store:store,fetch:fetch).snapshot?.current == 71,"same role cache")
    prefs.set("US",forKey:"pet.hoyolab.server")
    check(EnergySession(defaults:prefs,store:store,fetch:fetch).snapshot == nil,"server isolation")
    prefs.set("JP",forKey:"pet.hoyolab.server")
    e.refresh(force:true)
    change("2")
    check(e.snapshot == nil && e.fetching && responses.count == 2 && prefs.data(forKey:cache) == nil,"B starts immediately")
    respond(72)
    check(e.fetching && e.snapshot == nil && prefs.data(forKey:cache) == nil,"ignore late A")
    respond(80)
    check(e.snapshot?.current == 80 && e.snapshot?.live(at:now).secondsToFull == nil,"missing time")
    check(e.statusLine().contains("80/240") && e.statusLine(compact:true).contains("回滿時間未知"),"full and compact labels")
    e.refresh(force:true)
    e.unlink()
    respond(33)
    check(e.snapshot == nil && !e.linked && !e.fetching && prefs.data(forKey:cache) == nil && credentials.isEmpty,"unlink")
    prefs.set(saved,forKey:cache)
    change("1")
    change("1")
    responses.removeFirst()(.failure(ZZZNoteError.notLoggedIn))
    check(e.fetching && e.error == nil,"same role relink ignores stale error")
    respond(239,60)
    let start=e.snapshot!.fetchedAt
    check(e.consumeFullNotice(visible:true,at:start) == nil,"not yet")
    check(e.consumeFullNotice(visible:false,at:start+61) == nil,"hidden")
    check(e.consumeFullNotice(visible:true,at:start+62) == nil,"estimated full is not confirmed")
    e.refresh(force:true)
    respond(240,0)
    check(e.consumeFullNotice(visible:false) == nil,"hidden confirmed full")
    check(e.consumeFullNotice(visible:true) == 240,"deferred full notice")
    check(e.consumeFullNotice(visible:true,at:start+63) == nil,"only once")
    refuseToken = true
    let original = credentials
    do {
        try e.link(role:"3",server:"US",id:"456",token:"other")
        check(false,"save failure")
    } catch { check(e.role == "1" && credentials == original,"overlay blocked") }
    e.unlink()
    do {
        try e.link(role:"3",server:"US",id:"456",token:"other")
        check(false,"save failure")
    } catch { check(!e.linked && credentials.isEmpty,"failed save cannot revive old account") }
    for restore in [nil,0,-1,1,999999] as [Int?] {
        let extra = restore.map { ",\"restore\":\($0)" } ?? ""
        let payload = Data("{\"retcode\":0,\"data\":{\"energy\":{\"progress\":{\"current\":80,\"max\":240}\(extra)}}}".utf8)
        let note = try HoYoLABZZZ.parse(payload)
        let live = EnergySnapshot(role:"1",server:"JP",current:note.current,max:note.max,restore:note.restore,fetchedAt:now).live(at:now+100000)
        check(live.current == 80 && live.secondsToFull == nil,"invalid restore never implies full")
    }
    let snap = EnergySnapshot(role:"1",server:"JP",current:238,max:240,restore:420,fetchedAt:now)
    check(snap.live(at:now+59).current==238 && snap.live(at:now+60).current==239 && snap.live(at:now+420).current==240,"partial interval")
    check(EnergySnapshot(role:"1",server:"JP",current:240,max:240,restore:nil,fetchedAt:now).live(at:now).secondsToFull == 0,"confirmed full")
    check(HoYoLABZZZ.credentials(id:"",token:"ltuid_v2=123; other=mock") == nil,"missing token")
    check(HoYoLABZZZ.credentials(id:"",token:"ltoken_v2=mock; other=mock") == nil,"missing ID")
    check(HoYoLABZZZ.credentials(id:"",token:"ltoken_v2=mock==; ltuid_v2=123")?.1 == "mock==","valid fields")
    check(HoYoLABZZZ.credentials(id:"123",token:"other=data; ltoken_v2=test") == nil,"incomplete paste must not use previous account")
    print("PASS energy session, stale replies, unlink, rollback, offline cache, unknown restore, timed refill, deferred notice, input validation")
}
try energyTests()
// Advance one simulated day at the scan cadence without changing the system clock.
func dayOfDisplayChanges() {
    let main = CGRect(x:0, y:0, width:1920, height:1080)
    let second = CGRect(x:-1080, y:-500, width:1080, height:1920)
    let game = ActivityWindow(pid:91, bounds:main, opaque:true, game:true, id:77, onScreen:true, layer:0)
    let slides = ActivityWindow(pid:80, bounds:second, opaque:true, game:false, id:78, onScreen:true, layer:0)
    var session = PlaySession()
    for secondOfDay in 0..<86400 {
        let phase = (secondOfDay / 60) % 6
        let screens = phase == 2 ? [main] : [main,second]
        let visible: [ActivityWindow]
        let expected: GameShield.Destination
        switch phase {
        case 0,5: visible = []; expected = .normal
        case 1: visible = [game]; expected = .rest(1)
        case 2: visible = [game]; expected = .hidden
        case 3: visible = [game,slides]; expected = .hidden
        default: visible = [slides]; expected = .rest(0)
        }
        let result = session.destination(front: phase == 1 || phase == 2 ? 91 : 80,
            activeGame: phase == 1 || phase == 2, windows: visible, displays: screens,
            fits: Array(repeating:true, count:screens.count), preferred:0, now:Double(secondOfDay))
        check(result == expected, "display route at simulated second \(secondOfDay)")
    }
    print("PASS 86400 simulated scans, game, presentation, portrait screen disconnect and return")
}
dayOfDisplayChanges()

func dueBatteryTest() throws {
    var replies: [(Result<ZZZNote,Error>)->Void] = []
    let session = EnergySession(defaults:prefs, store:.init(read: { _,_ in fatalError("no keychain") },
        write: { _,_ in fatalError("no keychain") }, remove: { _ in .init() }),
        fetch: { _,_,_,_,reply in replies.append(reply); return {} })
    try session.link(role:"1",server:"JP",id:"123",token:"mock",verified:ZZZNote(current:239,max:240,restore:60),remember:false)
    let c = Companion3D(energy:session)
    c.panel = panel(p.panelSize)
    c.closePanel = panel(NSSize(width:108,height:32))
    c.panel.alphaValue = 0
    c.panel.ignoresMouseEvents = true
    c.panel.orderFrontRegardless()
    defer { c.panel.orderOut(nil) }
    c.pack = p.pack
    c.screen = display
    c.setMode(.quiet)
    c.emotesEnabled = false
    let due = LocalReminder(kind:.zzzBattery, fireAt:Date(timeIntervalSinceNow:-5))
    check(due.statusLine(at: due.fireAt.addingTimeInterval(-3600)).hasSuffix("剩 1 時 0 分") &&
          due.statusLine(at: due.fireAt.addingTimeInterval(-60.1)).hasSuffix("剩 2 分") &&
          due.statusLine(at: due.fireAt).hasSuffix("提醒已到"), "reminder clock rounds up until due")
    c.activeReminder = due
    c.shielded = true
    c.checkReminders(now:1)
    check(replies.isEmpty && c.activeReminder == due,"game holds battery reminder")
    c.shielded = false
    for i in 2...7 { c.checkReminders(now:Double(i)) }
    check(replies.count == 1 && c.activeReminder == due,"single refresh, no early estimate")
    replies.removeFirst()(.success(ZZZNote(current:82,max:240,restore:56880)))
    c.checkReminders(now:8)
    check(c.activeReminder == nil && c.reminderInspectLine()?.contains("82/240") == true,"consumption supersedes estimate")
    c.activeReminder = due
    c.checkReminders(now:9)
    replies.removeFirst()(.failure(URLError(.notConnectedToInternet)))
    c.checkReminders(now:10)
    check(c.reminderInspectLine() == due.kind.banner,"offline remains explicitly estimated")
    c.activeReminder = due
    c.checkReminders(now:11)
    replies.removeFirst()(.success(ZZZNote(current:240,max:240,restore:0)))
    c.checkReminders(now:12)
    check(c.reminderInspectLine()?.contains("已回滿") == true && session.consumeFullNotice(visible:true) == nil,
          "manual and confirmed reminders coalesced")
    c.checkReminders(now:73)
    check(c.reminderInspectLine() == nil && replies.isEmpty,"no duplicate reminder")
    c.activeReminder = due
    c.checkReminders(now:74)
    check(session.fetching && replies.count == 1, "due reminder awaits server")
    c.toggleOffline()
    check(!session.fetching && c.activeReminder == nil && c.reminderInspectLine() == due.kind.banner,
          "offline cancels pending sync and delivers local estimate")
    replies.removeFirst()(.success(ZZZNote(current:10,max:240)))
    c.activeReminder = due
    c.checkReminders(now:75)
    check(replies.isEmpty && session.snapshot?.current == 240 && !session.confirmedFull, "offline reminder never queries")
    session.setOffline(false)
    print("PASS blocked, refreshing, spent, offline and confirmed energy reminders")
}
try dueBatteryTest()

func energyScheduleTest() throws {
    var replies = [(Result<ZZZNote,Error>) -> Void]()
    var cancelled = 0
    let session = EnergySession(defaults:prefs, store:.init(read:{ _,_ in fatalError("unexpected read") },
        write:{ _,_ in fatalError("unexpected write") },remove:{ _ in .init() }),
        fetch:{ _,_,_,_,reply in replies.append(reply); return { cancelled += 1 } })
    try session.link(role:"9",server:"prod_gf_jp",id:"123",token:"mock",remember:false)
    let c = Companion3D(energy:session)
    defer { c.hoyolabTimer?.invalidate(); session.unlink() }
    c.setupDiscoverabilityChrome()
    check(session.updated == nil && replies.isEmpty && c.hoyolabTimer == nil, "toolbar construction never starts sync")
    for window in [c.hoverPanel!, c.hintPanel!] {
        check(!window.canBecomeKey && !window.canBecomeMain && window.ignoresMouseEvents &&
              window.hasShadow && window.alphaValue == 0 && !window.hidesOnDeactivate, "passive overlay")
    }
    check(!p.panel.hasShadow && p.closePanel.hasShadow && !p.closePanel.ignoresMouseEvents, "separate pet and close button policies")
    c.startHoYoLABIfLinked()
    check(replies.isEmpty && c.hoyolabTimer == nil,"wait for first display decision")
    c.shielded = false
    c.updateEnergySchedule()
    check(replies.count == 1 && c.hoyolabTimer?.isValid == true,"one initial sync")
    c.snoozeUntil = .distantFuture
    c.updateEnergySchedule()
    c.hoyolabTick()
    check(replies.count == 1 && cancelled == 1 && c.hoyolabTimer == nil,"snooze cancels background sync")
    c.snoozeUntil = nil
    c.refuge = area
    c.updateEnergySchedule()
    check(replies.count == 1 && !session.fetching,"secondary display refuge remains paused")
    c.refuge = nil
    c.shielded = true
    c.updateEnergySchedule()
    c.refreshHoYoLABFromMenu()
    check(replies.count == 2 && session.fetching,"manual refresh allowed when hidden")
    c.toggleOffline()
    check(cancelled == 2 && !session.fetching && c.hoyolabTimer == nil,"offline cancels manual refresh")
    c.shielded = false
    c.updateEnergySchedule()
    c.hoyolabTick()
    c.refreshHoYoLABFromMenu()
    check(replies.count == 2,"no timer or manual request offline")
    c.toggleOffline()
    for _ in 0..<5 { c.updateEnergySchedule(); c.hoyolabTick() }
    check(replies.count == 3 && session.fetching,"resume once")
    for reply in replies.dropLast() { reply(.failure(ZZZNoteError.notLoggedIn)) }
    check(session.fetching && session.pause == nil,"late reply ignored")
    replies.last?(.success(ZZZNote(current:90,max:240)))
    c.toggleOffline()
    c.toggleOffline()
    check(replies.count == 3, "rapid toggles respect a fresh snapshot")
    c.shielded = true
    c.updateEnergySchedule()
    c.toggleHiddenSync()
    check(c.hoyolabTimer != nil && replies.count == 3, "opt in while hidden respects ten-minute throttle")
    c.toggleHiddenSync()
    check(c.hoyolabTimer == nil, "disable background timer again")
    print("PASS startup, hide, game refuge, hidden refresh, offline cancellation and throttled resume")
}
try energyScheduleTest()

check(CompanionStatus.snoozed(.distantFuture).shortTitle == "已收起","manual hide")
check(CompanionStatus.snoozed(Date(timeIntervalSinceNow:599)).shortTitle == "收起 10 分","timed hide")
check(p.pack.specCount == 26 && p.pack.stretchLimit == nil && p.pack.clip("stretch").images.count == 69,"full stretch")
print("PASS manual and timed hide, 26 clips, uncropped 69-frame stretch")
func packLimitsTest() throws {
    func rejects(_ test: () throws -> Void) -> Bool {
        do { try test(); return false } catch is PackIssue { return true } catch { return false }
    }
    for (file, limit) in [(PackFile.frame, 8_000_000), (.mask, 20_000_000),
                          (.manifest, 2_000_000), (.extras, 200_000)] {
        var budget = PackBudget()
        try budget.reserve(bytes: limit, for: file)
        check(rejects { try budget.reserve(bytes: limit + 1, for: file) }, "per-file limit")
    }
    // Exercise both accounting limits without allocating hundreds of MiB.
    var budgets = [PackBudget(), PackBudget()]
    for i in budgets.indices {
        for _ in 0..<10 { try budgets[i].reserve(bytes: 20_000_000, for: .mask) }
        try budgets[i].reserve(bytes: 192 * 1024 * 1024 - 200_000_000, for: .frame)
        check(rejects { try budgets[i].reserve(bytes: 1, for: .frame) }, "total bytes")
        check(rejects { try budgets[i].reserve(pixels: 48_000_001, maskPixels: 1) }, "clip pixels")
        check(rejects { try budgets[i].reserve(pixels: 16_000_001, maskPixels: 16_000_001) }, "mask pixels")
        for _ in 0..<6 { try budgets[i].reserve(pixels: 48_000_000, maskPixels: 16_000_000) }
        try budgets[i].reserve(pixels: 12_000_000, maskPixels: 1)
        check(rejects { try budgets[i].reserve(pixels: 1, maskPixels: 1) }, "total pixels")
    }
    print("PASS independent base and Extras budgets at the limit and one unit over")
}
try packLimitsTest()

func packFallbackTest() throws {
    let bad = FileManager.default.temporaryDirectory.appendingPathComponent("pack-test-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: bad, withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:bad) }
    let good = URL(fileURLWithPath: CommandLine.arguments[1])
    try Data(contentsOf: good.appendingPathComponent("manifest.json")).write(to:bad.appendingPathComponent("manifest.json"))
    prefs.set(bad.path,forKey:"packPath")
    prefs.set(good.path,forKey:"previousPackPath")
    let recovered = p.initialPack(defaults:prefs, fallback:[])
    check(recovered?.specCount == 26 && recovered?.stretchLimit == nil && recovered != nil &&
          prefs.string(forKey:"packPath") == good.path && prefs.object(forKey:"previousPackPath") == nil,"pack recovery")
    prefs.removeObject(forKey:"packPath")
    prefs.set(good.path,forKey:"previousPackPath")
    check(p.initialPack(defaults:prefs, fallback:[]) != nil &&
          prefs.string(forKey:"packPath") == good.path && prefs.object(forKey:"previousPackPath") == nil,
          "promote a lone previous path")
    let boot = Companion3D()
    let resources = PetRuntime.resources
    PetRuntime.resources = bad
    check(boot.startupBuiltInPack() == nil && prefs.string(forKey:"packPath") == good.path,
          "unavailable built-in does not erase paths")
    PetRuntime.resources = resources
    prefs.set(bad.path,forKey:"previousPackPath")
    check(boot.panel == nil && boot.startupBuiltInPack()?.specCount == 26 &&
          prefs.object(forKey:"packPath") == nil && prefs.object(forKey:"previousPackPath") == nil &&
          prefs.bool(forKey:"preferBuiltInPack"), "restore before panels exist")
    prefs.removeObject(forKey:"preferBuiltInPack")
    print("PASS last usable pack, interrupted startup and restoration before panel creation")

    let copy = bad.appendingPathComponent("external")
    try FileManager.default.copyItem(at:good, to:copy)
    let external = try PetPack(rootURL:copy)
    try FileManager.default.moveItem(at:copy, to:bad.appendingPathComponent("unavailable"))
    check(external.clip("greeting").spec.id == "greeting" && external.clip("walk").spec.id == "walk",
          "uncached clips survive a disconnected folder")
    check((try? PetPack(rootURL:copy)) == nil, "cannot load missing folder again")
    print("PASS snapshot playback after source folder disappears")
}
try packFallbackTest()

func checkDisplayPreferences() {
    let domain = "local.dereqina.test.displays." + UUID().uuidString
    let saved = UserDefaults(suiteName:domain)!
    defer { saved.removePersistentDomain(forName:domain) }
    saved.set(["screen":"first","x":0.35],forKey:"manualHome")
    var memory = PositionMemory.load(saved)
    check(memory.fixed?.fraction == 0.35 && memory.recent == memory.fixed, "migrate old position")
    memory.recent = HomePosition(key:"second",fraction:0.72)
    memory.save(saved)
    var sizes = PetSizes()
    sizes.set(108,for:"first")
    sizes.set(216,for:"second")
    sizes.save(saved)
    let next = UserDefaults(suiteName:domain)!
    check(PositionMemory.load(next) == memory, "recent position never replaces fixed position")
    check(PetSizes.load(next).width("first") == 108 && PetSizes.load(next).width("second") == 216, "two widths persist")
    let restored = Companion3D()
    saved.set("stay", forKey:"companionMode")
    saved.set(false, forKey:"pet.pinned")
    saved.set(true, forKey:"lockClickThrough")
    saved.set(false, forKey:"followAllSpaces")
    saved.set(false, forKey:"pet.explore")
    saved.set(true, forKey:"pet.reduceMotion")
    restored.loadPreferences(next)
    check(restored.mode == .stay && !restored.pinned, "restore mode and level")
    check(restored.lockClickThrough && !restored.followAllSpaces, "restore pass and spaces")
    check(!restored.approachCursor && !restored.seekSill, "migrate disabled exploration")
    check(restored.reduceMotionPreference == true && restored.widthPt == sizes.fallback, "restore motion and width")
    saved.set(true, forKey:"pet.approachCursor")
    restored.loadPreferences(next)
    check(restored.approachCursor && !restored.seekSill, "explicit approach overrides only its legacy setting")
    next.set(["first":-1, "second":900],forKey:PetSizes.key)
    next.set(["fixed":["x":"incorrect"]],forKey:PositionMemory.key)
    check(PetSizes.load(next).widths.isEmpty && PositionMemory.load(next).fixed == nil, "bad preferences ignored")
    print("PASS positions, per-display sizes, migration and invalid saved values")
}
checkDisplayPreferences()

func frameCacheChecks() throws {
    guard p.pack.hasPoses else { return }
    let pack = try PetPack(rootURL: p.pack.rootURL)
    let store = FrameStore()
    let idle = pack.clip("idle")
    let first = DisplaySample(clip: idle, index: 0, flipped: false)
    let nativePixels = CGSize(width: 288, height: 312)
    func native(_ sample: DisplaySample) -> CGImage? {
        store.frame(sample, pack: pack, pixels: nativePixels) {
            FrameStore.nativeFrame(sample, pack: pack, compact: true).map {
                FrameStore.Frame(image: $0, x: (288 - $0.width) / 2, y: 0)
            }
        }?.image
    }
    let original = native(first)
    guard let original else { check(false, "decode native frame"); return }
    check(original.width < 288 && original.height == 312, "transparent columns removed")
    check(store.bytes == original.bytesPerRow * original.height, "stride-based cost")
    func restoredPixels(_ frame: CGImage) -> Data {
        let context = CGContext(data: nil, width: 288, height: 312, bitsPerComponent: 8,
                                bytesPerRow: 288 * 4, space: frame.colorSpace!,
                                bitmapInfo: frame.bitmapInfo.rawValue)!
        context.draw(frame, in: CGRect(x: (288 - frame.width) / 2, y: 0, width: frame.width, height: 312))
        return Data(bytes: context.data!, count: context.bytesPerRow * context.height)
    }
    var clips = [String: LoadedClip]()
    for id in ["idle", "start", "walk", "stop", "rightstart", "rightwalk", "rightstop"] {
        let clip = pack.clip(id)
        clips[id] = clip
        for index in clip.images.indices {
            let sample = DisplaySample(clip: clip, index: index, flipped: false)
            let cached = native(sample)
            guard let cached else { check(false, "native cache admission"); return }
            guard let full = FrameStore.nativeFrame(sample, pack: pack) else {
                check(false, "decode reference frame"); return
            }
            check(restoredPixels(cached) == restoredPixels(full), "lossless centered frame")
            check(store.bytes <= FrameStore.limit, "bounded frame store")
        }
    }
    check(pack.cachedClipCount == 7 && clips.allSatisfy { pack.clip($0.key) === $0.value },
          "return trip retains both directions")
    check(native(first) === original, "all 210 frames fit without evicting idle")
    var renders = 0
    func reduced(_ sample: DisplaySample, _ owner: PetPack) -> CGImage? {
        store.frame(sample, pack: owner, pixels: FrameCanvas.nativeSize) {
            renders += 1
            let image = original.cropping(to: CGRect(x: 0, y: 0, width: 16, height: 16))!
            return FrameStore.Frame(image: image, x: 0, y: 0)
        }?.image
    }
    let thumbnail = reduced(first, pack)
    check(thumbnail?.width == 16 && reduced(first, pack) === thumbnail
          && renders == 1, "size change invalidates native pixels and reuses thumbnail")
    let replacement = DisplaySample(clip: p.pack.clip("idle"), index: 0, flipped: false)
    _ = reduced(replacement, p.pack)
    check(renders == 2, "pack change invalidates matching frame IDs")
    // Charge the full native stride for each key to exercise overflow without
    // allocating a large synthetic pack. Loop frames must displace transitions.
    store.clear()
    let full = FrameStore.nativeFrame(first, pack: pack)!
    let entry = FrameStore.Frame(image: full, x: 0, y: 0)
    let capacity = FrameStore.limit / entry.cost
    for id in ["start", "rightstart", "idle"] {
        let clip = clips[id]!
        for index in clip.images.indices {
            let sample = DisplaySample(clip: clip, index: index, flipped: false)
            _ = store.frame(sample, pack: pack, pixels: nativePixels) { entry }
            check(store.bytes <= FrameStore.limit, "fixed byte budget during overflow")
        }
    }
    check(store.bytes == capacity * entry.cost, "overflow exercised at native stride")
    for index in idle.images.indices {
        let sample = DisplaySample(clip: idle, index: index, flipped: false)
        let hit = store.frame(sample, pack: pack, pixels: nativePixels) { nil }
        check(hit?.image === full, "transitions cannot displace an idle loop")
    }
    let idleImages = idle.images
    store.remember(idleImages[0], filtered: (idleImages[0], 0), cost: entry.cost)
    check(store.bytes <= FrameStore.limit && store.filtered(idleImages[0]) == nil,
          "blend endpoints share the byte bound with the sprite cache")
    store.clear()
    for i in 0...2 {
        store.remember(idleImages[i], filtered: (idleImages[i], CGFloat(i)), cost: entry.cost)
    }
    check(store.bytes == 2 * entry.cost && store.filtered(idleImages[0]) == nil &&
          store.filtered(idleImages[2])?.inset == 2, "only the two latest blend endpoints survive")
    _ = pack.clip("perch")
    check(pack.cachedClipCount == 6, "unrelated clips restore normal limit")
    pack.setActiveClip("perch")
    pack.trimCache()
    store.clear()
    check(pack.cachedClipCount == 2 && store.bytes == 0 && store.filtered(idleImages[2]) == nil,
          "pressure retains only idle and active clips and clears all filtered pixels")
    let window = PetChromePanel(size: NSSize(width: 144, height: 156))
    let view = Pet3DView(frame: .zero)
    view.companion = p
    window.contentView = view
    view.setFrameSample(replacement)
    func checkPixels(_ layer: CALayer, composite: Bool, mirrored: Bool = false) {
        let image = layer.contents as! CGImage
        let scale = window.backingScaleFactor
        let w = Int(view.bounds.width * scale), h = Int(view.bounds.height * scale)
        let frame = layer.frame
        let x = Int(frame.minX * scale), y = Int(frame.minY * scale)
        check(CGFloat(x) == frame.minX * scale && CGFloat(y) == frame.minY * scale &&
              frame.width * scale == CGFloat(image.width) && frame.height * scale == CGFloat(image.height)
              && layer.contentsScale == scale && layer.transform.m11 == (mirrored ? -1 : 1),
              "sprite uses integer device pixels")
        func surface() -> CGContext {
            CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: image.colorSpace!, bitmapInfo: image.bitmapInfo.rawValue)!
        }
        let reference = surface(), restored = surface()
        reference.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: reference, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        if composite { view.paintFrame(view.bounds) }
        else { view.drawFramed(view.currentImage!, flipped: false, alpha: 1) }
        NSGraphicsContext.restoreGraphicsState()
        // Undo the layer's mirror before comparing every pixel, including the margins.
        let left = mirrored ? w - x - image.width : x
        restored.setBlendMode(.copy)
        restored.draw(image, in: CGRect(x: left, y: y, width: image.width, height: image.height))
        check(memcmp(reference.data!, restored.data!, w * h * 4) == 0,
              "bitmap matches full draw at \(w)×\(h), composite=\(composite), mirror=\(mirrored)")
    }
    for screen in NSScreen.screens {
        window.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.midY))
        for width in [144, 216, 180, 145, 144, 108, 144] {
            window.setContentSize(PetSizes.size(width))
            let children = view.subviews.compactMap { $0 as? FrameCanvas }
            check(children.count == 1, "single renderer after resize")
            guard let canvas = children.first else { continue }
            check(canvas.frame == view.bounds && canvas.hitTest(.zero) == nil &&
                  !canvas.isAccessibilityElement(), "parent owns interaction")
            canvas.updateLayer()
            let layers = canvas.layer?.sublayers ?? []
            check(layers.count == 2 && layers.last?.contents != nil, "upright character displayed")
            if width != 144 {
                let sprite = layers.last!
                check(layers.first?.contents != nil && sprite.bounds.width < view.bounds.width,
                      "separate shadow and compact sprite")
                checkPixels(sprite, composite: false)
                let firstImage = sprite.contents as! CGImage
                view.flipX = true
                canvas.updateLayer()
                let mirrored = sprite.contents as! CGImage
                check(mirrored === firstImage || (mirrored.dataProvider!.data! as Data) ==
                      (firstImage.dataProvider!.data! as Data), "mirror reuses identical pixels")
                checkPixels(sprite, composite: false, mirrored: true)
            }
            view.previousSample = DisplaySample(clip: replacement.clip, index: 12, flipped: false)
            view.prevImage = replacement.clip.images[12]
            view.crossfadeAlpha = 0.5
            canvas.updateLayer()
            check(layers.first?.contents == nil && layers.last?.contents != nil, "blend replaces both layers")
            checkPixels(layers.last!, composite: true)
            view.endBlend()
            view.currentImage = nil
            canvas.updateLayer()
            check(layers.allSatisfy { $0.contents == nil }, "no old image after clear")
            view.setFrameSample(replacement)
        }
    }
    print("PASS frame reuse, clip limits, pressure, scale, pack replacement and layer transitions")
}
try frameCacheChecks()

func verifyCompanionOnly() {
    let front = PetRuntime.frontApp, scan = PetRuntime.activityWindows, windows = PetRuntime.windows
    let c = Companion3D()
    c.panel = PetChromePanel(size: c.panelSize, hasShadow: false)
    c.closePanel = PetChromePanel(size: NSSize(width:108,height:32))
    c.panel.alphaValue = 0
    c.panel.contentView = c.view
    c.view.companion = c
    c.pack = p.pack
    c.shielded = false
    c.move(to:display, fraction:0.5)
    c.panel.orderFrontRegardless()
    defer {
        c.timer?.invalidate()
        c.activityTimer?.invalidate()
        c.panel.orderOut(nil)
        NSWorkspace.shared.notificationCenter.removeObserver(c)
        PetRuntime.frontApp = front
        PetRuntime.activityWindows = scan
        PetRuntime.windows = windows
        prefs.removeObject(forKey: DesktopFlag.companionOnly.rawValue)
    }
    let box = CGRect(x: area.midX-210, y: area.midY-260, width: 420, height: 260)
    let anchor = CGPoint(x: box.midX, y: box.maxY)
    var apps = 0, lists = 0, ledges = 0
    PetRuntime.frontApp = { apps += 1; return nil }
    PetRuntime.activityWindows = { lists += 1; return [] as NSArray }
    PetRuntime.windows = { _ in ledges += 1; return [(140, box)] }
    check(!c.companionOnly && c.tryPerch(at: anchor), "default allows seating")
    c.applyForegroundRule(.quiet, name:"Test", identifier:"test")
    ledges = 0
    c.toggleCompanionOnly()
    check(c.seat == nil && c.trackedWindow == .zero && !c.ruleQuiet && c.foregroundRuleID == nil,
          "privacy releases seat and active rule")
    let reopened = Companion3D()
    reopened.loadPreferences(prefs)
    check(reopened.companionOnly && c.seekSill && c.avoidFullscreen, "privacy persists without changing original preferences")
    check(c.windowRects(only:140).isEmpty && !c.tryPerch(at:anchor) && c.nearbySill(in:area) == nil,
          "no manual, targeted, or autonomous window lookup")
    c.move(to:display, fraction:0.5)
    let head = CGPoint(x:c.panel.frame.midX, y:c.panel.frame.minY + c.panel.frame.height * 0.85)
    c.grab(head)
    c.drag(anchor)
    check(c.dragged && c.view.sillGuide == nil, "drag survives without ledge guide")
    c.release(clicks:1, at:anchor)
    check(c.held == nil && c.seat == nil, "drop without attaching")
    c.toggleHideShow()
    c.activeReminder = LocalReminder(kind:.rest, fireAt:Date(timeIntervalSinceNow:-1))
    c.refreshActivity()
    check(!c.panel.isVisible && c.activeReminder != nil, "manual hide still holds reminder")
    c.toggleSnooze()
    check(c.panel.isVisible && c.activeReminder == nil && c.reminderInspectLine() == LocalReminder.Kind.rest.banner,
          "manual reveal delivers local reminder")
    for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                 NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
        c.applicationsChanged(Notification(name:name))
    }
    check(apps == 0 && lists == 0 && ledges == 0 && c.panel.isVisible, "privacy makes zero desktop queries")
    c.toggleCompanionOnly()
    check(apps > 0 && lists > 0 && c.tryPerch(at:anchor) && ledges > 0, "resume foreground, routing and seating")
    c.restOnDisplay(display, now:PetRuntime.uptime())
    c.toggleCompanionOnly()
    check(c.refuge == nil && c.placement.beforeRefuge == nil && c.status.interactive, "leave game refuge immediately")
    c.toggleCompanionOnly()
    c.applyForegroundRule(.hide, name:"Test", identifier:"test")
    c.applyProtection(true, now:PetRuntime.uptime())
    c.toggleCompanionOnly()
    check(c.panel.isVisible && c.foregroundRule == .automatic, "release a rule hide without the game cooldown")
    print("PASS companion-only mode, zero desktop reads, dragging, reminder, sleep, restored seating and refuge exit")
}
verifyCompanionOnly()
