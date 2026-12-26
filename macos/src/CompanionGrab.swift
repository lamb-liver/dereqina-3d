import AppKit
import Foundation
import CoreGraphics

// Grab, drag, drop, stroke, click, walk gait, and landing.
extension Companion3D {
    func applicationDidResignActive(_ notification: Notification) {
        cancelAllInteraction()
    }

    func cancelAllInteraction() {
        cancelTap()
        tapRepeat.reset()
        queuedAction = nil
        let now = PetRuntime.uptime()
        interaction.finish(at:now)
        if held != nil {
            held = nil
            grabSpeech.end()
            if sway.grip != nil { sway = DragSway() }
            view.dragTiltDeg = 0
            if dragged { dragged = false; dropToFloor(now:now) }
        }
    }

    func cancelTap() {
        patAt = nil
        pendingTap = nil
        candidate = nil
        singleTap?.invalidate()
        singleTap = nil
    }

    func confirmTap() {
        guard let zone = pendingTap else { return }
        cancelTap()
        guard status.interactive, held == nil, !passThrough, !menuOpen else { return }
        if canRespond {
            let now = PetRuntime.uptime()
            social.contact(now)
            let key = pack.characterZones.isEmpty || pendingDialogue.isEmpty ? zone.name : pendingDialogue
            let spoken = speak(tapRepeat.note(key, now: now) ? "repeat" : key)
            if !spoken {
                switch zone {
                case .head, .beret: break
                case .leftShoe, .rightShoe: respond("!", .systemOrange)
                case .shoulder: respond("✦", .systemTeal)
                case .coat: respond("♪", .systemPink)
                }
            }
        } else {
            switch zone {
            case .head, .beret: break
            case .leftShoe, .rightShoe: respond("!", .systemOrange)
            case .shoulder: respond("✦", .systemTeal)
            case .coat: respond("♪", .systemPink)
            }
        }
        if seat != nil {
            if state == .perched && canRespond && pack.hasPoses { seatedReply(zone) }
        } else {
            triggerAction(pack.hasClip(zone.reply) ? zone.reply : "greeting")
        }
    }

    func grab(_ point: CGPoint, clicks: Int? = nil) {
        guard status.interactive, !passThrough else { return }
        cancelPendingTurn()
        let f=panel.frame
        let hit = PetTouch.zone(x:(point.x-f.minX)/f.width,y:(point.y-f.minY)/f.height,seated:seat != nil, pack: pack)
        let grabbedZone = hit.0
        grabbedDialogue = hit.1
        let now = PetRuntime.uptime()
        let zone: PetTouch = canRespond && (pack.hasPoses || !pack.characterZones.isEmpty) ? grabbedZone : .coat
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
        if !pack.characterZones.isEmpty {
            return PetTouch.zone(x:(point.x-f.minX)/f.width, y:ny, seated:seat != nil, pack:pack).0.isHeadPat
        }
        if seat != nil { return ny >= 0.54 && ny <= 0.84 }
        return ny >= 0.74 && ny <= 0.995
    }

    func drag(_ point: CGPoint) {
        guard var offset = held, !interaction.wonStroke else { return }
        if !dragged {
            let head = strokesEnabled && !quiet && !reduceMotionEnabled && canRespond &&
                candidate?.zone.isHeadPat == true && pointerOverHead(point) && canPatHead()
            guard interaction.startsDrag(dx:point.x-grabStart.x, dy:point.y-grabStart.y,
                                         width:panel.frame.width, allowHead:head) else {
                lastPointer = point
                _ = handleStroke(at:point, now:PetRuntime.uptime())
                return
            }
            cancelTap()
            tapRepeat.reset()
            interaction.interrupt()
            grabSpeech.begin(PetRuntime.uptime())
            grabSpeech.noteLift(speak("lift"))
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
            let fromSeat = seat != nil || ["perch","swing","seatpat","seattilt","sit"].contains(view.sample?.clip.spec.id ?? "")
            // A seated pose cannot stay in the air. Start the held pose at once.
            if pack.externalGrab || sway.grip != nil { sway = DragSway() }
            lastGrabUpdate = PetRuntime.uptime()
            liftTime = lastGrabUpdate - (fromSeat ? Rules.heldPoseDelay : 0)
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

    func updateHeldPose(now: Double) {
        updatePreview(now: now, pointer: lastPointer)
        speakHeld(now: now)
        if reduceMotionEnabled {
            sway = DragSway()
            view.dragTiltDeg = 0
            return
        }
        // The hand keeps its original offset. Moving limbs never change the
        // capture radius, the preview position or the release impulse.
        let t = now-liftTime-Rules.heldPoseDelay
        let v=dragMotion.velocity(at:now)
        let level=effectiveLowPower ? nil : motionResponse.sample(v,time:now,scale:panel.frame.width/144)
        if t >= 0 && canRespond && pack.hasPoses {
            let wind = level != nil && pack.hasDragWind
            let name = wind ? "wind" : "wriggle"
            let c = pack.clip(name)
            if c.spec.id == name {
                let index = CompanionSchedule.heldFrame(time: t, fps: c.spec.fps,
                    frames: c.spec.frames, level: wind ? level : nil, external: pack.externalGrab)
                let switching = !["wind","wriggle"].contains(view.sample?.clip.spec.id ?? "")
                let fromSeat = switching && ["perch","swing","seatpat","seattilt","sit"].contains(view.sample?.clip.spec.id ?? "")
                if switching {
                    if fromSeat {
                        // Seat to held is a large pose change. Cut, do not blend two bodies.
                        view.endBlend()
                    } else {
                        view.previousSample = view.sample
                        view.prevImage = view.currentImage
                        view.prevFlipX = view.flipX
                    }
                }
                view.setFrameSample(DisplaySample(clip:c,index:index,flipped:false))
                if view.prevImage != nil && t < 0.12 { view.crossfadeAlpha = CGFloat(t/0.12) }
                else { view.endBlend() }
            }
        }
        let speed = v.dx
        let clearance = screen.map { position.y - floorOrigin(in:$0.visibleFrame) } ?? 0
        let freedom = min(1,max(0,clearance/32))
        // Pointer events and timer ticks both call this method. Integrate elapsed time once.
        let dt = pack.externalGrab ? max(0, now - lastGrabUpdate) : 1.0/30.0
        lastGrabUpdate = now
        if pack.externalGrab, let offset = held {
            sway.grip = CGPoint(x: offset.x / panelSize.width, y: offset.y / panelSize.height)
        }
        sway.advance(vx: Double(speed), dt: dt, held: true, freedom: perch.preview == nil ? Double(freedom) : 0)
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
            if sway.grip != nil { sway = DragSway() }
            respond("♪",.systemTeal)
            dragged = false
            grabSpeech.end()
            saveRecent()
            return
        }
        if dragged {
            dragged = false
            if let event = grabSpeech.releaseEvent(perched: false, now: now) { speak(event) }
            grabSpeech.end()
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

    func cancelPendingTurn() {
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
            case "perch","swing","seatpat","seattilt": start = 0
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

    func advanceDrop(in area:CGRect, now:Double) {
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

    static func walkFlip(facingLeft: Bool, clip: String) -> Bool {
        !facingLeft && (clip == "start" || clip == "walk" || clip == "stop")
    }

    var strideSpeed: CGFloat { 50.6 * panel.frame.width / 144.0 }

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

}
