// Exercise actual controller transitions with isolated preferences and a simulated ledge.
func checkSeatedTransitions() {
    check(CompanionTransitions.perchPhase(completedPat:true,builtIn:false,frames:75) == 0, "external perch")
    check(CompanionTransitions.perchPhase(completedPat:true,builtIn:true,frames:24) == 0, "short perch")
    resetPose()
    let ledge = CGRect(x:area.midX-200,y:area.midY-160,width:400,height:160)
    mockWindows = [(1001,ledge)]
    check(p.tryPerch(at:CGPoint(x:ledge.midX,y:ledge.maxY)), "sit for pat")
    let now = PetRuntime.uptime()
    p.enterState(.perched,clip:"seatpat",now:now)
    p.clipTime = 23.7 / 15
    tick()
    check(p.activeClipID == "perch" && p.frameIndex == 24 && p.view.prevImage == nil, "no duplicate frame or blend")
    tick(2)
    check(p.frameIndex == 25, "continue perch phase")
    for i in 0..<75 {
        let wait = CompanionTransitions.framesUntilPat(from:i)
        check((0...6).contains(wait), "pat entry wait bound")
        p.enterState(.perched,clip:"perch",now:now,firstFrame:i)
        p.enterState(.perched,clip:"seatpat",now:now)
        check(p.view.prevImage == nil, "no double image on entry")
    }
    let before = p.social.contacts
    for i in 0..<23 {
        p.enterState(.perched,clip:"seatpat",now:now)
        p.clipTime = Double(i)/15
        tick()
        let swing = p.perch.nextSwing
        p.kickFeet()
        tick(3)
        check(p.activeClipID == "swing" && p.view.prevImage == nil && p.perch.nextSwing == swing &&
              p.social.contacts == before, "interrupted pat cannot complete")
        func startPat() {
            p.enterState(.perched,clip:"seatpat",now:now)
            p.clipTime = Double(i)/15
            tick()
        }
        startPat()
        p.beginRise(then:nil)
        check(p.state == .rising && p.view.prevImage == nil && p.perch.nextSwing == swing, "pat to rise")
        startPat()
        p.applyProtection(true,now:now)
        check(p.activeClipID == "perch" && p.view.prevImage == nil && p.perch.nextSwing == swing, "pat hidden")
        p.shielded = false
        startPat()
        let h = point(0.35,0.67), end = CGPoint(x:h.x+40,y:h.y+50)
        p.grab(h)
        p.drag(end)
        check(p.dragged && p.seat == nil && p.view.prevImage == nil &&
              p.perch.nextSwing == swing && p.social.contacts == before, "pat to drag")
        p.release(clicks:1,at:end)
        check(p.tryPerch(at:CGPoint(x:ledge.midX,y:ledge.maxY)), "reset ledge")
    }
    resetPose()
    print("PASS seated pat alignment, interruptions and external pack fallback")
}
checkSeatedTransitions()

func checkPointerDwell() {
    var dwell = PointerDwell()
    for i in 0...12 {
        let t = Double(i)/120
        dwell.sample(at:t, inside:true)
        if i % 4 == 0 { dwell.sample(at:t, inside:true) }
    }
    check(abs(dwell.duration - 0.1) < 1e-8, "120 Hz drag and simultaneous timer")
    dwell.sample(at:1, inside:false)
    dwell.sample(at:2, inside:true)
    dwell.sample(at:300, inside:true)
    check(dwell.duration == 0.1, "wake cannot fill dwell")
}
checkPointerDwell()

func checkClickWindow() {
    let interval = NSEvent.doubleClickInterval
    let click = ClickCandidate(zone:.coat, pressed:1, matchingSecond:false)
    check(click.count(reported:0,released:1.01,interval:interval) == nil, "zero count")
    check(click.count(reported:1,released:1.01+interval,interval:interval) == nil, "long press")
    func settle() { RunLoop.main.run(until:Date(timeIntervalSinceNow:interval + 0.04)) }
    resetPose()
    let body = point(0.5,0.55)
    let head = point(0.5,0.87)
    p.grab(body,clicks:1)
    p.release(clicks:0,at:body)
    settle()
    check(p.state == .idle, "zero count cannot start action")
    p.grab(body,clicks:1)
    p.release(clicks:1,at:body)
    mockCursor = body
    var longest = 0, run = 0, last = -1
    for _ in 0..<Int(interval * 30) {
        tick()
        let shown = p.view.sample!
        check(shown.clip.spec.id == "idle" && p.view.prevImage == nil, "pending idle fast path")
        run = shown.index == last ? run+1 : 1
        last = shown.index
        longest = max(longest,run)
    }
    check(longest <= 6, "no frozen anticipation")
    p.grab(head,clicks:2)
    check(p.activeClipID == "greeting", "cross-zone first single on second down")
    p.release(clicks:2,at:head)
    settle()
    check(p.queuedAction == "nuzzle", "cross-zone second single")
    resetPose()
    p.grab(head,clicks:1)
    p.release(clicks:1,at:head)
    p.grab(head,clicks:2)
    settle()
    check(p.state == .idle, "second press cancels single immediately")
    p.release(clicks:0,at:head)
    settle()
    check(p.state == .idle, "invalid second release cannot trigger stretch")
    print("PASS click boundaries, cross-zone singles, longest unchanged ticks at 30 Hz", longest)
}
checkClickWindow()

func checkAutonomousInterrupts() {
    resetPose()
    let original = PetRuntime.uptime
    var clock = original()
    PetRuntime.uptime = { clock }
    defer { PetRuntime.uptime = original }
    for id in ["nuzzle", "tuck", "greeting", "look", "stretch", "drowsy"] {
        let spec = p.pack.clip(id).spec
        var worst = 0.0
        for i in 0..<spec.frames {
            p.enterState(.action,clip:id,now:clock,firstFrame:i,autonomous:true)
            p.view.endBlend()
            p.triggerAction(id)
            check(p.frameIndex == i && p.queuedAction == nil, "same action never rewinds")
            let start = clock
            p.previousTime = clock
            p.triggerAction("boot")
            while p.activeClipID != "boot" && clock-start < 1 {
                clock += 0.125
                p.tick()
            }
            check(p.activeClipID == "boot" && p.queuedAction == nil, "player takes priority")
            worst = max(worst,clock-start)
        }
        check(worst <= 0.5, "reserve half a second for click confirmation")
        print("PASS interruption",id,spec.frames,"frames, max post-confirmation simulated seconds at 8 Hz",worst)
    }
    resetPose()
}
checkAutonomousInterrupts()

func checkGestureArbitration() {
    var g = CompanionInteraction()
    func sweep(_ start: Double, pressed: Bool, low: Bool) -> Int {
        var wins = 0
        for (i,x) in [0.46,0.5,0.54,0.5,0.46].enumerated() {
            if g.sample(x:x,y:0.88,seated:false,now:start+Double(i)*0.06,
                        pressed:pressed,lowPower:low,speed:30) != nil { wins += 1 }
        }
        return wins
    }
    g.finish(at:0)
    g.interrupt() // a stray exit resets travel only
    check(sweep(0,pressed:false,low:false)==0, "suppressed hover")
    check(sweep(0.31,pressed:false,low:true)==0, "low power hover")
    g.begin()
    check(sweep(1,pressed:true,low:true)==1 && sweep(4,pressed:true,low:true)==0, "one response while held")
    g.finish(at:5)
    check(sweep(5.31,pressed:false,low:false)==1, "hover resumes")
    var bodyWins = 0
    for i in 0...12 {
        if case .body = g.sample(x:0.42+Double(i)*0.02,y:0.61,seated:false,now:8+Double(i)*0.08,
                                 pressed:false,lowPower:false,speed:30) { bodyWins += 1 }
    }
    check(bodyWins == 1, "body sweep after dwell")
    let original = PetRuntime.uptime
    defer { PetRuntime.uptime = original; p.lowPowerMode = false }
    var now = original()+100
    for width in [108,144,180,216] {
        PetRuntime.uptime = original
        resetPose(width)
        p.resetBond()
        p.lowPowerMode = true
        now += 16
        PetRuntime.uptime = { now }
        let start = point(0.46,0.88)
        p.grab(start, clicks:1)
        for x in [0.50,0.54,0.50,0.46,0.54,0.46] {
            now += 0.06
            p.drag(point(x,0.88))
        }
        check(!p.dragged && p.social.contacts==1 && p.activeClipID=="look", "active low-power head pat \(width) \(p.activeClipID) contacts \(p.social.contacts) dragged \(p.dragged)")
        p.release(clicks:1,at:start)
        RunLoop.main.run(until:Date(timeIntervalSinceNow:NSEvent.doubleClickInterval+0.04))
        check(p.queuedAction == nil && p.social.contacts==1, "no tap after pat")
        p.lowPowerMode = false
        PetRuntime.uptime = original
        resetPose(width)
        let h = point(0.5,0.87)
        let edge = CompanionInteraction.headLimit(width:CGFloat(width))
        p.grab(h)
        p.drag(CGPoint(x:h.x+edge-0.1,y:h.y))
        check(!p.dragged, "head tolerance")
        let end = CGPoint(x:h.x+edge+0.1,y:h.y)
        p.drag(end)
        check(p.dragged, "unidirectional head drag")
        p.release(clicks:1,at:end)
    }
    resetPose()
    releaseAt(300)
    let anchor = point(0.5,0.55)
    p.grab(anchor)
    p.drag(CGPoint(x:anchor.x+30,y:anchor.y))
    check(p.dragged && p.drop == nil && !p.inDescent, "drag clears interrupted landing")
    p.applicationDidResignActive(Notification(name:NSApplication.didResignActiveNotification))
    check(p.held == nil && !p.dragged && p.queuedAction == nil, "cancel on focus loss")
    tick(80)
    check(p.state == .idle, "cancelled drag returns to floor")
    resetPose()
    print("PASS arbitration, power, suppression, body, four head limits, interrupted fall and focus loss")
}
checkGestureArbitration()

func checkDialogue() throws {
    let speechFont = PetHintView.font(dialogue: true)
    check(speechFont.fontName == "NaikaiFont-Regular", "bundled dialogue font")
    check(PetHintView.font(dialogue: false) == NSFont.systemFont(ofSize: 12, weight: .medium), "system hint font")
    let fontSample = "嗯？我的帽子歪了嗎？ 123" as NSString
    let measured = fontSample.size(withAttributes: [.font: speechFont])
    check(PetHintView.width(for: fontSample as String, dialogue: true, showsGlyph: false) == ceil(measured.width) + 24 &&
          measured.height <= 30, "dialogue font metrics")
    check(PetHintView.width(for: fontSample as String, dialogue: false) == ceil((fontSample as NSString).size(withAttributes: [.font: PetHintView.font(dialogue: false)]).width) + 40,
          "hint keeps glyph padding")
    let file = PetRuntime.resources!.appendingPathComponent("dialogue.inc")
    var dialogue = Dialogue(source: try String(contentsOf: file, encoding: .utf8))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data(dialogue.template.utf8).write(to: url, options: .withoutOverwriting)
    defer { try? FileManager.default.removeItem(at: url) }
    check(dialogue.load(url) && dialogue.usingCustom, "custom template")
    let sample = "\u{feff}#head|*|停用\r\nhead|day|午安\r\ngeneral|*|在呢\r\n"
    try Data(sample.utf8).write(to: url)
    check(dialogue.load(url) && dialogue.candidate("head", hour: 12, now: 0) == "午安", "custom event")
    check(dialogue.candidate("head", hour: 23, now: 0) == "在呢", "custom fallback")
    dialogue.restore()
    check(!dialogue.usingCustom && dialogue.load(url), "restore preserves file")
    for bad in ["", "#disabled", "head|*|好\nbad|*|錯", "head|no|a", "head|*|" + String(repeating:"字",count:33)] {
        try Data(bad.utf8).write(to: url)
        check(!dialogue.load(url) && !dialogue.usingCustom, "invalid custom file")
    }
    var recent: [String] = []
    for i in 0..<12 {
        let now = Double(i * 6)
        guard let text = dialogue.candidate("head", hour: 12, now: now) else { fatalError("head replies") }
        check(!recent.suffix(3).contains(text), "exclude recent lines")
        dialogue.shown(text, now: now)
        recent.append(text)
        check(dialogue.candidate("lift", hour: 12, now: now + 5.99) == nil, "cross-event cooldown")
        check(dialogue.candidate("lift", hour: 12, now: now + 6.00) != nil, "cooldown ends at 6.00")
    }
    check(dialogue.candidate("general", hour: 23, now: 72) == "這麼晚了，別太勉強自己。", "night line")
    check(dialogue.candidate("beret", hour: 12, now: 72) != nil, "beret lines")
    check(dialogue.candidate("repeat", hour: 12, now: 72) != nil, "repeat lines")
    check(dialogue.candidate("struggle", hour: 12, now: 72) != nil, "struggle lines")
    check(dialogue.candidate("hold", hour: 12, now: 72) != nil, "hold lines")
    check(dialogue.candidate("return", hour: 8, now: 72) != nil, "morning return lines")
    check(dialogue.candidate("return", hour: 23, now: 72) != nil, "night return lines")
    check(dialogue.candidate("rest", hour: 12, now: 72) != nil, "serious rest lines")
    dialogue.restore()
    let legacy = "head|*|午安\ngeneral|*|在呢\n"
    try Data(legacy.utf8).write(to: url)
    check(dialogue.load(url) && dialogue.candidate("return", hour: 12, now: 80) == "在呢", "legacy custom falls back")
    dialogue.restore()
    var grab = GrabSpeech()
    grab.begin(0)
    grab.noteLift(true)
    check(grab.holdEvent(1) == nil && grab.shortGrab(1), "lift spoken skips second line")
    check(grab.holdEvent(6) == "hold", "long grab is resigned")
    check(grab.releaseEvent(perched: true, now: 6) == "perch", "perch beats drop")
    check(grab.releaseEvent(perched: false, now: 1) == "drop", "short release drops")
    check(p.pack.hitZones.hasBeret, "built-in beret")
    check(PetTouch.zone(x:0.5,y:0.90,seated:false,zones:p.pack.hitZones) == .beret, "stand beret hit")
    check(PetTouch.zone(x:0.5,y:0.80,seated:false,zones:p.pack.hitZones) == .beret, "stand brim")
    check(PetTouch.zone(x:0.5,y:0.799,seated:false,zones:p.pack.hitZones) == .head, "stand brim to head")
    check(PetTouch.zone(x:0.5,y:0.70,seated:true,zones:p.pack.hitZones) == .beret, "seat beret hit")
    check(PetTouch.zone(x:0.5,y:0.63,seated:true,zones:p.pack.hitZones) == .beret, "seat brim")
    check(PetTouch.zone(x:0.5,y:0.629,seated:true,zones:p.pack.hitZones) == .head, "seat brim to head")
    check(PetTouch.zone(x:0.5,y:0.90,seated:false,zones:HitZones()) == .head, "missing beret keeps head")
    check(PetTouch.beret.reply == "nuzzle" && PetTouch.head.reply == "nuzzle", "hat tap still nuzzles")
    check(PetTouch.zone(x:0.50,y:0.87,seated:false,zones:p.pack.hitZones) == .beret, "canonical hat click is beret")
    check(PetTouch.zone(x:0.50,y:0.88,seated:false,zones:p.pack.hitZones).isHeadPat, "canonical pat point stays in head band")
    check(PetTouch.zone(x:0.35,y:0.68,seated:true,zones:p.pack.hitZones).isHeadPat, "seated pat point stays in head band")
    check(!PetTouch.coat.isHeadPat && !PetTouch.shoulder.isHeadPat, "body zones are not head pats")
    for width: CGFloat in [108,144,180,216] {
        for x in [area.minX,area.maxX-width] {
            let pet = CGRect(x:x,y:area.maxY-234,width:width,height:234)
            let size = CGSize(width:210,height:30)
            let origin = Dialogue.origin(pet:pet,size:size,area:area,toolbar:nil)!
            let box = CGRect(origin:origin,size:size)
            check(area.contains(box) && !box.intersects(pet), "screen edge, clear of stretch")
            check(Dialogue.origin(pet:pet,size:size,area:area,toolbar:box) == nil, "no space")
        }
    }
    let oldClock = PetRuntime.uptime
    var clock = oldClock()
    PetRuntime.uptime = { clock }
    defer { PetRuntime.uptime = oldClock; p.hideHoverChrome(); p.panel.orderOut(nil) }
    resetPose()
    p.setupDiscoverabilityChrome()
    p.panel.alphaValue = 0
    p.panel.orderFrontRegardless()
    p.tap(1, zone:.head)
    check(p.hintPanel?.isVisible == false, "tap waits for double click")
    p.confirmTap()
    check(p.hintPanel?.isVisible == true && p.hintPanel?.ignoresMouseEvents == true, "speech is passive")
    check(p.hintView?.usesDialogueFont == true, "tap uses Naikai")
    check(p.hintView?.showsGlyph == false && p.hintView?.batteryFraction == nil, "dialogue bubble is text only")
    check(p.view.emote == nil, "dialogue tap hides decorative glyph")
    p.tap(2, zone:.head)
    check(p.tapRepeat.count == 0, "double click clears repeat")
    p.tapRepeat.reset()
    check(!p.tapRepeat.note("beret", now: clock) && !p.tapRepeat.note("beret", now: clock + 0.4), "repeat starts after two")
    clock += 6
    p.dialogue.restore()
    p.tapRepeat.reset()
    _ = p.tapRepeat.note("beret", now: clock)
    _ = p.tapRepeat.note("beret", now: clock + 0.3)
    p.pendingTap = .beret
    p.confirmTap()
    check(p.tapRepeat.count == 3, "third beret tap")
    let tease = p.hintView?.text ?? ""
    check(["我還在這裡喔。","嗯，我有注意到。","慢慢來，不用一直點。","怎麼了，還有事嗎？"].contains(tease), "third tap speaks repeat")
    check(!p.hintPanel!.frame.intersects(p.panel.frame), "head stays visible")
    let first = p.hintView!.text
    p.speak("lift")
    check(p.hintView?.text == first, "no rapid second bubble")
    p.speak("water", notice:"記得補充水分")
    check(p.hintView?.text == "記得補充水分", "reminder survives cooldown")
    check(p.hintView?.usesDialogueFont == false, "reminder resets font")
    clock += 6
    p.speak("full", notice:"電量已回滿", full:true)
    check(p.hintView!.text.hasPrefix("電量已回滿 · ") && p.hintView!.batteryFraction == nil && p.hintView?.showsGlyph == false, "combined full notice stays text only")
    check(p.hintView?.usesDialogueFont == false, "combined notice keeps system font")
    p.hideHoverChrome()
    check(!p.hintPanel!.isVisible, "no orphan bubble")
    print("PASS speech, recent lines, clock, size, edges, touch and reminder priority")
}
try checkDialogue()

func checkTimeAndReturn() throws {
    func stamp(_ year:Int,_ month:Int,_ day:Int,_ hour:Int,_ minute:Int) -> Date {
        var parts = DateComponents()
        parts.year = year; parts.month = month; parts.day = day
        parts.hour = hour; parts.minute = minute
        return PetRuntime.calendar().date(from: parts)!
    }
    let evening = Date(timeIntervalSince1970: 1_700_000_000)
    let oldNow = PetRuntime.now
    let oldUptime = PetRuntime.uptime
    // checkDialogue advances its own fake uptime past the real clock and leaves
    // Dialogue.lastShown there. Start far enough ahead that the 6 s cooldown
    // and leftover hint deadline cannot swallow the morning line.
    var clock = oldUptime() + 120
    PetRuntime.uptime = { clock }
    defer {
        PetRuntime.now = oldNow
        PetRuntime.uptime = oldUptime
        PetRuntime.defaults.removeObject(forKey: "pet.lastMorningGreetDay")
        p.cancelReminder()
        p.hideHoverChrome()
    }
    func ready() {
        // resetPose ticks. Keep those ticks off the morning window so they
        // cannot consume the once-a-day greeting before the assertion.
        PetRuntime.now = { evening }
        p.cancelReminder()
        PetRuntime.defaults.removeObject(forKey: "pet.lastMorningGreetDay")
        resetPose()
        p.setupDiscoverabilityChrome()
        p.panel.alphaValue = 0
        p.panel.orderFrontRegardless()
        p.hideHoverChrome()
        clock += 6
        p.dialogue.restore()
        check(p.panel.isVisible && p.hintPanel != nil && p.hintView != nil, "speech chrome ready")
        check(p.dialogue.candidate("morning", hour: 8, now: clock) != nil, "morning candidate ready")
    }

    ready()
    PetRuntime.now = { stamp(2026, 12, 25, 8, 0) }
    check(p.status.interactive && p.refuge == nil && p.reminderBanner == nil, "morning greet starts interactive")
    check(p.localClock().hour == 8 && p.localDayKey() == "2026-12-25", "fake morning clock")
    check(p.maybeMorningGreet(now: clock), "first morning meeting greets")
    check(PetRuntime.defaults.string(forKey: "pet.lastMorningGreetDay") == "2026-12-25", "morning day persisted")
    let first = p.hintView?.text ?? ""
    check(["早安，昨晚睡得好嗎？","早呀，今天有什麼安排嗎？","早安，又見面了呢。","早安，今天想先做哪件事？"].contains(first),
          "morning line")
    check(!p.maybeMorningGreet(now: clock + 1), "same session does not replay morning")
    PetRuntime.now = { stamp(2026, 12, 25, 9, 30) }
    check(!p.maybeMorningGreet(now: clock + 2), "same day relaunch stays quiet")
    PetRuntime.now = { stamp(2026, 12, 26, 6, 0) }
    clock += 6
    check(p.maybeMorningGreet(now: clock), "next morning greets again")
    check(PetRuntime.defaults.string(forKey: "pet.lastMorningGreetDay") == "2026-12-26", "next morning day persisted")

    ready()
    PetRuntime.now = { stamp(2026, 12, 25, 15, 0) }
    mockCursor = CGPoint(x: -9000, y: -9000)
    _ = p.handleWelcome(at: mockCursor, now: clock)
    clock += 901
    _ = p.handleWelcome(at: mockCursor, now: clock)
    mockCursor = CGPoint(x: p.panel.frame.midX, y: p.panel.frame.midY)
    clock += 0.05
    check(p.handleWelcome(at: mockCursor, now: clock), "return after leaving")
    check(["look","greeting","nuzzle"].contains(p.activeClipID), "return clip")
    let back = p.hintView?.text ?? ""
    check(["你回來了。我在這裡。","你回來了。","我在這裡。","嗯，看到你了。","嗯，我在這裡呢。"].contains(back),
          "return line")
    check(p.dialogue.candidate("return", hour: 15, now: clock + 5.99) == nil, "return cooldown 6s")
    check(p.dialogue.candidate("return", hour: 15, now: clock + 6.00) != nil, "return cooldown ends at 6.00")

    ready()
    PetRuntime.now = { stamp(2026, 12, 25, 8, 10) }
    p.activeReminder = LocalReminder(kind: .rest, fireAt: PetRuntime.now().addingTimeInterval(-1))
    clock += 1
    p.checkReminders(now: clock, at: PetRuntime.now())
    check(!p.maybeMorningGreet(now: clock), "morning waits for reminder")
    check(PetRuntime.defaults.string(forKey: "pet.lastMorningGreetDay") == nil, "blocked morning does not persist")
    check((p.hintView?.text ?? "").contains("該起來休息一下囉"), "reminder keeps the banner")
    print("PASS morning once, return greeting and reminder priority")
}
try checkTimeAndReturn()
