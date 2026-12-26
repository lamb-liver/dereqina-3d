import AppKit
import Foundation
import CoreGraphics

// Tick loop, playback, cursor handling, and state machine.
extension Companion3D {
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
        let flip = !pack.hasRightGait && Self.walkFlip(facingLeft: facingLeft, clip: id)
        var targetFrame = DisplaySample(clip:c, index:min(c.spec.frames-1,max(0,firstFrame)), flipped:flip)
        if let source {
            var change = targetFrame.difference(from: source, threshold: pack.manifest.alphaThreshold)
            // A manual interruption need not coincide with double support.
            // Find the closest part of the deceleration, including a partial turn.
            if pack.hasPoses && next == .stopWalk && firstFrame == 0 && c.spec.frames >= 18 {
                let early = state == .startWalk && source.index < 8
                let indices = early ? 10...17 : 0...9
                var score = Double.infinity
                for i in indices {
                    let frame=DisplaySample(clip:c,index:i,flipped:flip)
                    let cost=frame.difference(from:source,threshold:pack.manifest.alphaThreshold)
                    if cost < score { targetFrame=frame; score=cost }
                }
                change=score
            }
            if (next == .idle || next == .perched) && firstFrame == 0 && c.spec.loop && source.clip.spec.id != id {
                var best = targetFrame, score = change
                for i in stride(from:1,to:c.spec.frames,by:1) {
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
            let large = Polish.largePoseChange(prevClip: source.clip.spec.id, nextClip: c.spec.id) || Polish.dissimilarPose(change)
            crossfadeDuration = (!blend || next == .landing || reduceMotionEnabled) ? 0.001 : (large ? 0.06 : (gait ? 0.12 : 0.18))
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
            if id=="perch" && canRespond && lifeEnabled && pack.hasPoses {
                pack.prefetch("swing")
                if pack.hasClip("seattilt") { pack.prefetch("seattilt") }
            }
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

    func launch(in area:CGRect, now:Double) {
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

    func rest(_ now:Double) {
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
        let spoken: Bool
        switch result {
        case .head(let response):
            spoken = speak("pat")
            reply = pack.hasPoses && social.contacts >= 3 &&
                (response == "look" || (social.contacts == 8 && response == "drowsy")) ? "nuzzle" : response
        case .body(let response):
            spoken = speak("coat")
            reply = response
            _ = inactivity.observe(now:now, userMoved:true)
            life.noteInteraction()
            life.remember(reply)
        }
        if seat != nil {
            if pack.hasPoses { seatedReply(.head) }
            return true
        }
        triggerAction(reply)
        if !spoken {
            switch reply {
            case "nuzzle","look": break
            case "greeting": respond("♪",.systemPink)
            case "tuck": respond("✦",.systemOrange)
            default: respond("zZ",.systemIndigo)
            }
        }
        return true
    }

    func handleWelcome(at cursor: CGPoint, now: Double) -> Bool {
        let moved = lastUserCursor.map { hypot(cursor.x - $0.x, cursor.y - $0.y) > 2.5 } ?? false
        lastUserCursor = cursor
        let welcome = inactivity.observe(now: now, userMoved: moved || PetRuntime.buttons() != 0)
        guard welcome, canAutonomous else { return false }
        guard state == .idle, seat == nil, refuge == nil else { return false }
        if reminderHoldsSpeech() { return false }
        let reply = Rules.returnClip(contacts: social.contacts, poses: pack.hasPoses)
        life.remember(reply)
        life.noteInteraction()
        enterState(.action, clip: reply, now: now, autonomous:true)
        let spoken = speak("return")
        if !spoken && social.contacts < 3 { respond("♪", .systemPink) }
        return true
    }

    func isProtectedTitlebar(_ point: CGPoint) -> Bool {
        seat != nil && Safety.titlebarStrip(trackedWindow).contains(point)
    }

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
                                         seated: seat != nil)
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

        if menuOpen || held != nil { updateHint(now: now) }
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
                stretchLimit: activeClipID == "stretch" ? pack.stretchLimit : nil,
                alignFrames: pack.builtInPoses && !effectiveLowPower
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
        var sample = DisplaySample(clip:clip,index:frameIndex,flipped:!pack.hasRightGait && Self.walkFlip(facingLeft:facingLeft,clip:activeClipID))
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
        checkReminders(now: now, at: PetRuntime.now())
        if maybeMorningGreet(now: now) { return true }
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
                    if reminderHoldsSpeech() { return true }
                    let reply = Rules.returnClip(contacts: social.contacts, poses: pack.hasPoses)
                    enterState(.action,clip:reply,now:now, autonomous:true)
                    let spoken = speak("return")
                    if !spoken && social.contacts < 3 { respond("♪",.systemPink) }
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
            if finished {
                enterState(.perched, clip: "perch", now: now)
                speak("perch")
            }

        case .perched:
            if !trackSeat(now: now) { return }
            guard invalidSeatSince == nil else {return}
            if activeClipID=="swing" || activeClipID=="seatpat" || activeClipID=="seattilt" {
                if finished || clipTime >= clip.spec.duration || !canRespond {
                    let complete = canRespond && (finished || clipTime >= clip.spec.duration)
                    if complete { perch.nextSwing = PetRuntime.random(5.5...11) }
                    if complete && activeClipID == "seattilt" {
                        perch.nextSeattilt = now + 22
                    }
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
            else if canAutonomous && pack.hasClip("seattilt") && now >= perch.nextSeattilt {
                enterState(.perched,clip:"seattilt",now:now)
            }

        case .rising:
            guard trackSeat(now: now) else { return }
            // Presentation may anticipate a frame by a few milliseconds.
            // Keep ledge departure on the original physical timeline.
            let releaseFrame = (clip.spec.frames - 1) * 31 / 35
            if invalidSeatSince == nil && (finished || clipTime * clip.spec.fps >= Double(releaseFrame)) {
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
        if social.away >= Rules.awayDrowsyAfter(hour: localClock().hour) && social.stage < 2 {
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
        if exploring && !companionOnly && seekSill && visit == nil && now >= nextVisitAt {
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
