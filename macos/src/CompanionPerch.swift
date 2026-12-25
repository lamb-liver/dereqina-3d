import AppKit

struct PerchObservation {
    fileprivate var lastSill: CGWindowID?
    fileprivate var nextPreviewCheck = 0.0
    fileprivate(set) var preview: Companion3D.Support?
    var nextSwing = 2.2
    var nextSeattilt = 12.0
}

extension Companion3D {
    func windowRects(only target: CGWindowID? = nil) -> [(CGWindowID, CGRect)] {
        guard !companionOnly else { return [] }
        if let windows = PetRuntime.windows { return windows(target) }
        let options: CGWindowListOption = target == nil ? [.optionOnScreenOnly, .excludeDesktopElements] : [.optionIncludingWindow]
        guard let top = PetRuntime.screens().first?.frame.maxY,
              let info = CGWindowListCopyWindowInfo(options, target ?? kCGNullWindowID) else { return [] }
        let excluded = [panel, closePanel, hoverPanel, hintPanel].map { UInt32($0?.windowNumber ?? 0) }
        return (info as NSArray).compactMap { item in
            guard let window = item as? NSDictionary else { return nil }
            return WindowScan.ledge(window, top: top, excluding: excluded)
        }
    }

    private func seatLevel(_ box:CGRect, in area:CGRect, size:CGSize) -> CGFloat {
        min(box.maxY, area.maxY - size.height * (1-CGFloat(pack.manifest.seatYFrac)))
    }

    private func lipLevel(_ box:CGRect, seatY:CGFloat) -> CGFloat {
        // Adjacent tiled windows can overlap by a couple of points.
        min(box.maxY-5,seatY-1)
    }

    // Preview and tracking must agree even when resizing pushes the seat toward window controls.
    private func visibleSeat(on box: CGRect, preferredX: CGFloat, level y: CGFloat,
                             area: CGRect, size: CGSize, front: [CGRect]) -> (x: CGFloat, line: CGRect)? {
        let anchor = size.width * CGFloat(pack.manifest.sitXFrac)
        let insets = Safety.titlebarInsets()
        let left = max(box.minX+CGFloat(insets.left),area.minX+anchor)
        let right = min(box.maxX-CGFloat(insets.right),area.maxX-size.width+anchor)
        guard left <= right else { return nil }
        let x = min(right,max(left,preferredX))
        guard Safety.seatClearsTitlebar(hipX: Double(x), boxMinX: Double(box.minX), boxMaxX: Double(box.maxX), insets: insets) else { return nil }
        let lip = lipLevel(box,seatY:y)
        if y < box.maxY-0.5 && front.contains(where: { $0.contains(CGPoint(x:x,y:box.maxY-5)) }) { return nil }
        let half = min(58,size.width*0.34)
        var lo = max(box.minX+2,x-half)
        var hi = min(box.maxX-2,x+half)
        for cover in front where cover.minY <= lip && cover.maxY > lip {
            if cover.maxX <= x { lo = max(lo,cover.maxX+1) }
            else { hi = min(hi,cover.minX-1) }
        }
        // Keep a visible seat on both sides of the anchor. Clip the
        // guide to the unobstructed portion of the window's top edge.
        guard x-lo >= 12, hi-x >= 12 else { return nil }
        return (x, CGRect(x:lo,y:y-1.5,width:hi-lo,height:3))
    }

    func land(on box: CGRect, x: CGFloat, front: [CGRect] = []) -> Bool {
        let pt = CGPoint(x: x, y: box.maxY - 5)
        guard let disp = PetRuntime.screens().first(where: { $0.frame.contains(pt) }) else { return false }
        guard allowed(disp) else { return false }
        let area = disp.visibleFrame
        let ptWidth = screen == disp ? widthPt : rememberedWidth(disp)
        let sz = PetSizes.size(ptWidth)
        let y = seatLevel(box,in:area,size:sz)
        guard y >= box.minY + 8, box.maxY <= area.maxY + 32 else { return false }
        guard let hit = visibleSeat(on: box, preferredX: x, level: y, area: area, size: sz, front: front) else { return false }
        let origin = CGPoint(x:hit.x-sz.width*CGFloat(pack.manifest.sitXFrac),
                             y:y-sz.height*CGFloat(pack.manifest.seatYFrac))
        guard origin.y + sz.height*0.88 <= area.maxY, origin.y >= area.minY - 6 else { return false }
        view.insideShelf = y < box.maxY - 0.5
        if screen != disp {
            followDisplay(disp)
            adoptWidth(ptWidth)
        }
        if panel.frame.size != sz {
            position = origin
            panel.setFrame(NSRect(origin:alignedOrigin(origin,on:disp),size:sz),display:true)
        } else if position != origin { position = origin; panel.setFrameOrigin(alignedOrigin(position,on:disp)) }
        return true
    }

    // Only one resolver may choose a support for a preview or a new seat.
    // Automatic visits use the hip anchor only. Manual drops can also target the pointer.
    struct Support {
        let id: CGWindowID
        let box: CGRect
        let x: CGFloat
        let line: CGRect
    }

    func sill(at point: CGPoint, pointer: CGPoint? = nil) -> Support? {
        guard let display = screen else { return nil }
        let area = display.visibleFrame
        let size = panel.frame.size
        let base = size.height * CGFloat(pack.manifest.seatYFrac)
        let epsilon:CGFloat = 0.000001 // avoid missing the exact boundary after subtracting fractional anchors
        var front = [CGRect]()
        for (id,box) in windowRects() {
            defer { front.append(box) }
            let y = seatLevel(box,in:area,size:size)
            let nearPointer = pointer.map { abs($0.y-box.maxY) <= 20 && $0.x >= box.minX && $0.x <= box.maxX } ?? false
            let nearHip = abs(point.y-box.maxY) <= 28+epsilon
            let sole = point.y - base + size.height*CGFloat(pack.manifest.footYFrac)
            let nearSole = pointer != nil && abs(sole-box.maxY) <= 14
            let topEdge = pointer != nil && y < box.maxY && abs(point.y-y) <= 3 && box.maxY <= area.maxY+32
            guard nearPointer || nearHip || nearSole || topEdge, pointer != nil || y >= box.maxY-epsilon,
                  box.maxY <= area.maxY+32, y >= box.minY+8, y-base >= area.minY-epsilon,
                  (box.minX <= point.x+epsilon && point.x <= box.maxX+epsilon) || nearPointer else { continue }
            guard let hit = visibleSeat(on: box, preferredX: point.x, level: y, area: area, size: size, front: front),
                  nearPointer || abs(hit.x-point.x) <= 24.01 else { continue }
            return Support(id: id, box: box, x: hit.x, line: hit.line)
        }
        return nil
    }

    func updatePreview(now: Double, pointer: CGPoint) {
        guard !companionOnly, dragged, held != nil, status.interactive, !passThrough else { clearPreview(); return }
        if now >= perch.nextPreviewCheck {
            perch.nextPreviewCheck = now + (effectiveLowPower ? 0.064 : 0.032)
            perch.preview = sill(at: sitPoint, pointer: pointer)
        }
        guard let hit = perch.preview else { view.sillGuide = nil; return }
        var line = hit.line.offsetBy(dx: -panel.frame.minX, dy: -panel.frame.minY)
        line.origin.y = min(view.bounds.height - 6, max(3, line.minY))
        view.sillGuide = line.intersection(view.bounds.insetBy(dx: 2, dy: 2))
    }

    func clearPreview() {
        perch.preview = nil
        perch.nextPreviewCheck = 0
        view.sillGuide = nil
    }

    func tryPerch(at point: CGPoint, expected: CGWindowID? = nil, shown: Support? = nil, pointer: CGPoint? = nil) -> Bool {
        guard let target = sill(at:point,pointer:pointer),
              expected == nil || expected == target.id else { return false }
        if let shown {
            // Mouse-up can be several points past the last drag sample.
            // Recheck support at the final pointer, not the previous X.
            guard shown.id == target.id, abs(shown.box.maxY-target.box.maxY) <= 6 else { return false }
        }
        let id = target.id, box = target.box, x = target.x
        guard land(on:box,x:x) else { return false }
        view.dragTiltDeg = 0
        let now = PetRuntime.uptime()
        seat = (id, (x - box.minX) / box.width)
        perch.lastSill=id
        perch.nextSwing = PetRuntime.random(1.2...2.8)
        // Keep the existing random sequence. Seated tilt uses a fixed first delay.
        perch.nextSeattilt = PetRuntime.uptime() + 16
        trackedWindow = box; velocity = .zero; visit = nil
        hop = nil
        invalidSeatSince = nil; stableSince = now; nextWindowCheck = 0
        standAt = now + PetRuntime.random(24...45)
        facingLeft = false
        enterState(.sitDown, clip: "sit", now: now)
        syncMenu()
        return true
    }

    // A missing sample is only evidence within a continuous observation period.
    // Preserve the seat, rise frame and drop plan, but require a new window scan.
    func resetSeatObservation() {
        guard seat != nil else { return }
        invalidSeatSince = nil
        nextWindowCheck = 0
        nextSeatProbe = 0
        mouseWasDown = false
    }

    func trackSeat(now: Double) -> Bool {
        guard let seat else { dropToFloor(now: now,cause:.lostSupport); return false }
        let pressed = PetRuntime.buttons() & 1 != 0
        let down = pressed && CompanionSchedule.trackingDrag(pressed: pressed, tracking: mouseWasDown, cursor: PetRuntime.cursor(), window: trackedWindow)
        let changed = down != mouseWasDown
        mouseWasDown = down
        // Keep the slower occlusion scan. Between scans ask WindowServer about
        // only the seated window. Any change must pass the full visibility test.
        if !changed && now < nextWindowCheck {
            if invalidSeatSince != nil || now < nextSeatProbe { return true }
            nextSeatProbe = now + (effectiveLowPower ? 0.105 : 0.055)
            if let match = windowRects(only: seat.id).first(where: { $0.0 == seat.id }),
               match.1 == trackedWindow { return true }
        }
        nextSeatProbe = now + (effectiveLowPower ? 0.105 : 0.055)
        let windows = windowRects()
        var grace = 0.08
        if let i = windows.firstIndex(where: { $0.0 == seat.id }) {
            let box = windows[i].1, x = box.minX + box.width * seat.fraction
            grace = 0.20
            if land(on: box, x: x, front: windows[..<i].map { $0.1 }) {
                if changed || down || box != trackedWindow || invalidSeatSince != nil { stableSince = now }
                trackedWindow = box; invalidSeatSince = nil
                nextWindowCheck = now + CompanionSchedule.seatInterval(still: now - stableSince, landing: state == .sitDown, dragging: down)
                return true
            }
        }
        if invalidSeatSince == nil { invalidSeatSince = now }
        if now - (invalidSeatSince ?? now) < grace {
            nextWindowCheck = now + 0.04
            return true
        }
        dropToFloor(now: now,cause:.lostSupport)
        return false
    }

    func nearbySill(in area: CGRect) -> (CGWindowID, CGPoint)? {
        let windows=windowRects(), size=panel.frame.size
        let base=size.height*CGFloat(pack.manifest.seatYFrac)
        let ax=size.width*CGFloat(pack.manifest.sitXFrac)
        var best:(CGWindowID,CGPoint)?
        var bestScore=CGFloat.infinity
        let floor=floorOrigin(in:area)
        for (index,window) in windows.enumerated() {
            let (id,box)=window
            let y=box.maxY, rise=y-base-floor
            let insets = Safety.titlebarInsets()
            let left=max(box.minX+CGFloat(insets.left),area.minX+ax), right=min(box.maxX-CGFloat(insets.right),area.maxX-size.width+ax)
            guard rise>=16 && rise<=2*size.height, y-base+size.height<=area.maxY,left<=right else {continue}
            let xs=[min(right,max(left,sitPoint.x)),left,right,(left+right)/2,(3*left+right)/4,(left+3*right)/4]
            for x in xs {
                guard Safety.seatClearsTitlebar(hipX: Double(x), boxMinX: Double(box.minX), boxMaxX: Double(box.maxX), insets: insets) else { continue }
                let dx=abs(x-sitPoint.x)
                guard dx<3.6*size.width else {continue}
                let clearance=CGRect(x:x-14,y:y-7,width:28,height:8)
                guard !windows[..<index].contains(where:{$0.1.intersects(clearance)}) else {continue}
                let score=dx + 0.55*rise + (id==perch.lastSill ? 1.5*size.width : 0)
                if score<bestScore {bestScore=score;best=(id,CGPoint(x:x,y:y))}
            }
        }
        return best
    }
}
