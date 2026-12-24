import AppKit
import Accelerate
import QuartzCore

// A single index identifies the displayed PNG and its alpha plane. Keeping the
// previous plane makes hit testing independent of eviction and prefetch timing.
struct DisplaySample {
    let clip: LoadedClip
    let index: Int
    let flipped: Bool

    func alpha(x: CGFloat, y: CGFloat) -> CGFloat {
        let s = clip.spec
        guard x >= 0, y >= 0, x < 1, y < 1 else { return 0 }
        let col = Int(x * CGFloat(s.maskWidth))
        let row = s.maskHeight - 1 - Int(y * CGFloat(s.maskHeight))
        let offset = (index * s.maskHeight + row) * s.maskWidth + (flipped ? s.maskWidth - 1 - col : col)
        return CGFloat(clip.mask[offset]) / 255
    }

    // Sparse silhouette comparison at a transition, never on the steady-state tick.
    func difference(from old: DisplaySample, threshold: UInt8) -> Double {
        let s = clip.spec
        guard s.maskWidth == old.clip.spec.maskWidth, s.maskHeight == old.clip.spec.maskHeight else { return 1 }
        let w = s.maskWidth, h = s.maskHeight
        return clip.mask.withUnsafeBytes { (a: UnsafeRawBufferPointer) in
            old.clip.mask.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                var union = 0, diff = 0
                let step = max(1, min(w,h) / 72)
                for y in stride(from: 0, to: h, by: step) {
                    let here = (index * h + y) * w, there = (old.index * h + y) * w
                    for x in stride(from: 0, to: w, by: step) {
                        let p = a[here+x] > threshold
                        let q = b[there + (flipped == old.flipped ? x : w-1-x)] > threshold
                        if p || q { union += 1 }
                        if p != q { diff += 1 }
                    }
                }
                return Double(diff) / Double(max(1,union))
            }
        }
    }
}

final class Pet3DView: NSView {
    var currentImage: NSImage? { didSet { invalidateFrame() } }
    var prevImage: NSImage?
    var prevFlipX = false
    var crossfadeAlpha: CGFloat = 1.0 { didSet { if abs(oldValue - crossfadeAlpha) > 0.005 { invalidateFrame() } } }
    var sillGuide: CGRect? { didSet { if oldValue != sillGuide { invalidateFrame() } } }
    var insideShelf = false { didSet { if oldValue != insideShelf { invalidateFrame() } } }

    // Feedback is drawn in the same panel and never expands the hit mask.
    var emote: EmoteParticle? { didSet { invalidateFrame() } }
    var shadowYFrac: CGFloat {
        guard let p = companion, let pack = p.pack else { return 0.032 }
        return CGFloat(p.seat != nil || p.refuge != nil ? pack.manifest.seatYFrac : pack.manifest.footYFrac)
    }
    var squashX: CGFloat = 1
    var squashY: CGFloat = 1
    var shadowWidthScale: CGFloat = 1
    var shadowHeightScale: CGFloat = 1
    var shadowAlpha: CGFloat {
        guard let p = companion else { return 0 }
        guard let area = p.screen?.visibleFrame else { return 0.82 }
        let clearance = max(0, p.position.y - p.floorOrigin(in: area))
        let pose = contactShadowPose(clearance: Double(clearance), panelH: Double(bounds.height),
                                     motion: p.walkSpeed, squashY: Double(squashY),
                                     seated: p.seat != nil || p.refuge != nil)
        if p.dragged { return CGFloat(pose.alpha) * max(0, 1 - clearance / 36.0) / max(0.05, 1 - min(1, clearance / max(40, bounds.height * 0.65))) }
        return CGFloat(pose.alpha)
    }

    func drawContactShadow() {
        let a = max(0.0, min(1.0, shadowAlpha))
        guard a > 0.02 else { return }
        let cx = bounds.midX
        let cy = bounds.height * shadowYFrac
        let baseW = bounds.width * 0.34 * max(0.55, shadowWidthScale)
        let baseH = max(4.0, bounds.height * 0.026) * max(0.55, shadowHeightScale)
        let layers: [(CGFloat, CGFloat, CGFloat)] = [
            (1.32, 1.35, 0.08),
            (1.00, 1.00, 0.14),
            (0.64, 0.65, 0.16)
        ]
        for (ws, hs, op) in layers {
            let w = baseW * ws, h = baseH * hs
            let rect = NSRect(x: cx - w * 0.5, y: cy - h * 0.45, width: w, height: h)
            NSColor(calibratedWhite: 0.0, alpha: op * a).setFill()
            NSBezierPath(ovalIn: rect).fill()
        }
    }

    private lazy var emoteShadow: NSShadow = {
        let s = NSShadow()
        s.shadowBlurRadius = 3.0
        s.shadowOffset = NSSize(width: 0, height: -1)
        return s
    }()

    private func drawEmotes() {
        guard let e = emote else { return }
        let u = companion?.reduceMotionEnabled == true ? 0.5 : max(0.0, min(1.0, e.age / e.duration))
        let fadeIn = min(1.0, u / 0.18)
        let fadeOut = 1.0 - max(0.0, (u - 0.62) / 0.38)
        let alpha = CGFloat(fadeIn * fadeOut)
        guard alpha > 0.02 else { return }
        let pop: CGFloat = u < 0.20 ? (0.82 + 0.26 * CGFloat(sin((u / 0.20) * Double.pi * 0.65))) : 1.0
        guard let glyph = PetGlyph.emote(e.text) else {
            // 未知符號維持原本文字繪製
            let fontSize = max(12.0, bounds.width * 0.115) * pop
            let x = bounds.width * e.startXFrac + e.driftX * CGFloat(sin(u * Double.pi * 1.6)) * (bounds.width / 144.0)
            let y = bounds.height * e.startYFrac + CGFloat(u) * bounds.height * 0.105
            emoteShadow.shadowColor = NSColor(calibratedWhite: 0.0, alpha: 0.38 * alpha)
            (e.text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: e.color.withAlphaComponent(alpha), .shadow: emoteShadow])
            return
        }
        let side = max(24.0, bounds.width * 0.21) * pop
        let cx = bounds.width * e.startXFrac + side * 0.45 + e.driftX * CGFloat(sin(u * Double.pi * 1.6)) * (bounds.width / 144.0)
        let cy = bounds.height * e.startYFrac + side * 0.45 + CGFloat(u) * bounds.height * 0.105
        var rect = NSRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
        rect.origin.x = min(max(2, rect.origin.x), bounds.width - side - 2)
        rect.origin.y = min(max(2, rect.origin.y), bounds.height - side - 2)
        let accent: NSColor = glyph == .battery ? PetIcons.lime : (glyph == .heart ? NSColor(srgbRed: 1.0, green: 0.42, blue: 0.62, alpha: 1) : e.color.blended(withFraction: 0.35, of: PetIcons.lime) ?? e.color)
        PetIcons.drawBadge(glyph: glyph, in: rect, accent: accent, alpha: alpha)
    }

    private func drawSillGuide() {
        let shelf = CGRect(x:bounds.width*0.14,y:bounds.height*shadowYFrac-2,width:bounds.width*0.72,height:4)
        guard let line = sillGuide ?? (insideShelf ? shelf : nil) else { return }
        func capsule(_ rect:CGRect, _ color:NSColor) {
            color.setFill()
            NSBezierPath(roundedRect:rect,xRadius:rect.height/2,yRadius:rect.height/2).fill()
        }
        if sillGuide == nil {
            capsule(line.offsetBy(dx:0,dy:-0.8).insetBy(dx:-0.8,dy:-0.8),NSColor(calibratedWhite:0.06,alpha:0.35))
            capsule(line,NSColor(calibratedRed:0.31,green:0.25,blue:0.22,alpha:0.89))
            capsule(CGRect(x:line.minX+1,y:line.maxY-1.4,width:line.width-2,height:1.2),
                    NSColor(calibratedRed:1,green:0.86,blue:0.61,alpha:0.92))
            return
        }
        capsule(line.insetBy(dx:-1.5,dy:-1.5),NSColor(calibratedWhite:0.06,alpha:0.60))
        capsule(line.insetBy(dx:-0.65,dy:-0.65),NSColor.white)
        capsule(line,NSColor(calibratedRed:0.07,green:0.62,blue:0.55,alpha:1))
        if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            NSColor.black.setStroke()
            let outline = NSBezierPath(roundedRect: line.insetBy(dx: -3, dy: -3), xRadius: 3, yRadius: 3)
            outline.lineWidth = 2
            outline.stroke()
            let label = NSAttributedString(string: "窗沿", attributes: [
                .font: NSFont.systemFont(ofSize: 10, weight: .bold),
                .foregroundColor: NSColor.white,
                .backgroundColor: NSColor.black
            ])
            label.draw(at: NSPoint(x: line.minX, y: line.maxY + 2))
        }
    }

    var dragTiltDeg: CGFloat = 0.0 { didSet { if abs(oldValue - dragTiltDeg) > 0.05 { invalidateFrame() } } }
    var flipX = false { didSet { if oldValue != flipX { invalidateFrame() } } }
    weak var companion: Companion3D?

    var sample: DisplaySample?
    var previousSample: DisplaySample?
    var blend: CGFloat {
        prevImage != nil && crossfadeAlpha < 0.99 ? max(0, crossfadeAlpha) : 1
    }

    func visibleAlpha(at point: CGPoint) -> CGFloat {
        guard let sample, bounds.contains(point), bounds.width > 0, bounds.height > 0 else { return 0 }
        var xf = SpriteXform()
        xf.scaleX = Double(squashX)
        xf.scaleY = Double(squashY)
        xf.tiltDeg = Double(dragTiltDeg)
        xf.pivotY = Double(shadowYFrac)
        let mapped = inverseSprite(nx: Double((point.x - bounds.minX)/bounds.width),
                                   ny: Double((point.y - bounds.minY)/bounds.height), xf: xf)
        if mapped.0 < 0 || mapped.1 < 0 || mapped.0 >= 1 || mapped.1 >= 1 { return 0 }
        let x = CGFloat(mapped.0), y = CGFloat(mapped.1)
        let weight = blend
        let current = sample.alpha(x: x, y: y) * weight
        guard weight < 1, let previousSample else { return current }
        // Match additive interpolation of premultiplied pixels in draw(_:).
        return current + previousSample.alpha(x:x,y:y) * (1-weight)
    }

    func setFrameSample(_ value: DisplaySample) {
        if sample == nil { configureCanvas() }
        sample = value
        flipX = value.flipped
        let image = value.clip.images[value.index]
        if currentImage !== image { currentImage = image }
    }

    func endBlend() {
        previousSample = nil
        prevImage = nil
        crossfadeAlpha = 1
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func keyDown(with event: NSEvent) {
        guard let pet = companion else { super.keyDown(with: event); return }
        switch event.charactersIgnoringModifiers {
        case "h", "H": pet.toggleHideShow()
        case "p", "P": pet.toggleLockClickThrough()
        case "+", "=": pet.requestWidth(pet.widthPt + 1)
        case "-", "_": pet.requestWidth(pet.widthPt - 1)
        case "g", "G": pet.doGreeting()
        case "q", "Q": pet.quitApp()
        default: super.keyDown(with: event)
        }
    }
    private func screenPoint(_ event: NSEvent) -> CGPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? PetRuntime.cursor()
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .menuButton }
    override func accessibilityLabel() -> String? { "德蕾琪娜 3D 選單" }
    override func isAccessibilityEnabled() -> Bool { companion?.canOpenPetMenu == true }
    override func accessibilityPerformShowMenu() -> Bool {
        guard let companion, companion.canOpenPetMenu else { return false }
        companion.openPetMenu()
        return true
    }
    override func accessibilityPerformPress() -> Bool { accessibilityPerformShowMenu() }

    // Keep custom packs on the AppKit path. The bundled canvas owns its pixel cache.
    private var canvas: FrameCanvas?

    var uprightSample: (DisplaySample, PetPack)? {
        guard prevImage == nil, emote == nil, sillGuide == nil, !insideShelf,
              !hasPoseTransform, let sample, let pack = companion?.pack, pack.hasPoses,
              sample.clip.images[sample.index] === currentImage else { return nil }
        return (sample, pack)
    }

    private var hasPoseTransform: Bool {
        abs(dragTiltDeg) > 0.05 || abs(squashX - 1) > 0.002 || abs(squashY - 1) > 0.002
    }

    func invalidateFrame() {
        if let canvas { canvas.needsDisplay = true }
        else { needsDisplay = true }
    }

    private func configureCanvas() {
        let eligible = window != nil && companion?.pack?.hasPoses == true
        if eligible, let canvas {
            if canvas.frame != bounds {
                canvas.frame = bounds
                canvas.needsDisplay = true
            }
            return
        }
        guard eligible || canvas != nil else { return }
        clearDetail()
        if eligible {
            let child = FrameCanvas(frame: bounds)
            child.wantsLayer = true
            child.layerContentsRedrawPolicy = .onSetNeedsDisplay
            canvas = child
            addSubview(child)
        } else {
            canvas?.removeFromSuperview()
            canvas = nil
        }
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        configureCanvas()
    }

    // Release transparent pixels and window controls between animation ticks.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        configureCanvas()
        window?.acceptsMouseMovedEvents = true
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect:.zero, options:[.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner:self, userInfo:nil))
    }
    override func mouseMoved(with event: NSEvent) {
        companion?.updateHit(at: screenPoint(event))
    }

    override func mouseDown(with event: NSEvent) {
        let point = screenPoint(event)
        guard let companion, companion.acceptsPointer(at: point) else { return }
        if event.modifierFlags.contains(.control) { companion.openPetMenu(event: event) }
        else { companion.grab(point, clicks:event.clickCount) }
    }
    override func mouseDragged(with event: NSEvent) { companion?.drag(screenPoint(event)) }
    override func mouseUp(with event: NSEvent) { companion?.release(clicks: event.clickCount, at: screenPoint(event)) }
    override func rightMouseDown(with event: NSEvent) {
        guard let companion, companion.acceptsPointer(at: screenPoint(event)) else { return }
        companion.openPetMenu(event: event)
    }
    // Reuse one native-size filter per strength. Never retain a cache per slider position.
    // Preserve alpha and leave translucent edges alone. Never resave a pack.
    private static let sRGBSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let detail: NSCache<NSImage,NSImage> = {
        let c = NSCache<NSImage,NSImage>()
        c.countLimit = 96
        c.totalCostLimit = 36 * 1024 * 1024
        return c
    }()
    private var detailMode: Int32?
    func clearDetail() {
        detail.removeAllObjects()
        detailMode = nil
        canvas?.clearFrames()
    }
    private func prepareDetail(_ mode: Int32) {
        guard detailMode != mode else { return }
        detail.removeAllObjects()
        detailMode = mode
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        configureCanvas()
        clearDetail()
        invalidateFrame()
    }

    private func sourceImage(_ input: NSImage) -> CGImage? {
        if canvas != nil, let pack = companion?.pack,
           let frame = input === currentImage ? sample : previousSample,
           frame.clip.images[frame.index] === input,
           let source = FrameStore.sourceImage(frame, pack: pack) { return source }
        return input.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    private func imageForDisplay(_ input: NSImage) -> FrameStore.FilteredImage {
        // Preserve the original 1× idle downsampling before cropping.
        if bounds.width <= 144, companion?.pack?.hasPoses == true,
           let spec = sample?.clip.spec, spec.id == "idle",
           spec.frames <= 96, spec.width == 288, spec.height == 312,
           window?.backingScaleFactor == 1, prevImage == nil {
            let w = Int(bounds.width), h = Int(bounds.height)
            guard w > 0, h > 0 else { return (input, 0) }
            guard let source = sourceImage(input),
                  let surface = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: 4*w, space: Self.sRGBSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (input, 0) }
            surface.interpolationQuality = .high
            surface.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let scaled = surface.makeImage() else { return (input, 0) }
            let output = NSImage(cgImage: scaled, size: bounds.size)
            return (output, 0)
        }
        guard bounds.width > 144, let spec = sample?.clip.spec,
              spec.width < 432, spec.width >= 144 else { return (input, 0) }
        let divisor:Int32 = bounds.width < 168 ? 14 : (bounds.width < 204 ? 9 : 7)
        let blendStore = prevImage != nil && !hasPoseTransform ? canvas?.store : nil
        if let ready = blendStore?.filtered(input) { return ready }
        if canvas == nil {
            prepareDetail(divisor)
            if let ready = detail.object(forKey: input) { return (ready, 0) }
        }
        guard let source = sourceImage(input) else { return (input, 0) }
        let w = source.width, h = source.height, row = 4*w
        guard w == spec.width, h == spec.height else { return (input, 0) }
        let flags = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        func context() -> CGContext? {
            CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:row,
                      space:Self.sRGBSpace,bitmapInfo:flags)
        }
        guard let a = context(), let b = context(), let src = a.data, let dst = b.data else { return (input, 0) }
        a.draw(source,in:CGRect(x:0,y:0,width:w,height:h))
        var from = vImage_Buffer(data:src,height:UInt(h),width:UInt(w),rowBytes:row)
        var to = vImage_Buffer(data:dst,height:UInt(h),width:UInt(w),rowBytes:row)
        let kernel: [Int16] = [0,-1,0,-1,Int16(divisor+4),-1,0,-1,0]
        guard vImageConvolve_ARGB8888(&from,&to,nil,0,0,kernel,3,3,divisor,nil,vImage_Flags(kvImageEdgeExtend)) == kvImageNoError else { return (input, 0) }
        // A/R/G/B bytes. Never convolve colour against transparent pixels.
        // Limit edge contrast to avoid bright fringes on hair, hands and trim.
        let before = src.assumingMemoryBound(to:UInt8.self)
        let after = dst.assumingMemoryBound(to:UInt8.self)
        for y in 0..<h {
            let rowBase = y * row
            let edgeRow = y == 0 || y == h - 1
            for x in 0..<w {
                let offset = rowBase + x * 4
                let aVal = before[offset]
                if aVal == 0 {
                    after[offset] = 0; after[offset+1] = 0; after[offset+2] = 0; after[offset+3] = 0
                    continue
                }
                if aVal != 255 || edgeRow || x == 0 || x == w - 1 ||
                    before[offset - row] != 255 || before[offset + row] != 255 ||
                    before[offset - 4] != 255 || before[offset + 4] != 255 {
                    after[offset] = aVal
                    after[offset+1] = before[offset+1]
                    after[offset+2] = before[offset+2]
                    after[offset+3] = before[offset+3]
                } else {
                    after[offset] = 255
                    let c1 = Int(before[offset+1]); after[offset+1] = UInt8(max(c1 - 20, min(c1 + 20, Int(after[offset+1]))))
                    let c2 = Int(before[offset+2]); after[offset+2] = UInt8(max(c2 - 20, min(c2 + 20, Int(after[offset+2]))))
                    let c3 = Int(before[offset+3]); after[offset+3] = UInt8(max(c3 - 20, min(c3 + 20, Int(after[offset+3]))))
                }
            }
        }
        // At 1.25× and 1.5×, eight native columns map to whole pixels
        // on Retina. Keep the full source for high-quality downsampling.
        let output: FrameStore.FilteredImage
        if canvas != nil, w == 288, h == 312, window?.backingScaleFactor == 2, !hasPoseTransform,
           bounds.width == 180 || bounds.width == 216,
           let cropped = FrameStore.insetImage(b) {
            let inset = CGFloat(w - cropped.width) * bounds.width / CGFloat(2 * w)
            output = (NSImage(cgImage: cropped, size: .zero), inset)
        } else {
            guard let filtered = b.makeImage() else { return (input, 0) }
            output = (NSImage(cgImage: filtered, size: input.size), 0)
        }
        blendStore?.remember(input, filtered: output, cost: row * h)
        if canvas == nil { detail.setObject(output.image, forKey: input, cost: row*h) }
        return output
    }

    func drawFramed(_ img: NSImage, flipped: Bool, alpha: CGFloat, operation: NSCompositingOperation = .sourceOver) {
        NSGraphicsContext.saveGraphicsState()
        if flipped {
            let t = NSAffineTransform()
            t.translateX(by: bounds.width, yBy: 0)
            t.scaleX(by: -1, yBy: 1)
            t.concat()
        }
        let prepared = imageForDisplay(img)
        let target = bounds.insetBy(dx: prepared.inset, dy: 0)
        prepared.image.draw(in: target, from: .zero, operation: operation, fraction: alpha)
        NSGraphicsContext.restoreGraphicsState()
    }

    override func draw(_ dirtyRect: NSRect) {
        if canvas != nil && NSGraphicsContext.current?.isDrawingToScreen == true {
            NSColor.clear.setFill()
            dirtyRect.fill(using: .copy)
            return
        }
        paintFrame(dirtyRect)
    }

    func paintFrame(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        guard let img = currentImage else { return }
        NSGraphicsContext.saveGraphicsState()
        drawSillGuide()
        drawContactShadow()
        NSGraphicsContext.current?.imageInterpolation = .high
        if hasPoseTransform {
            let pivot = NSPoint(x: bounds.midX, y: bounds.height * shadowYFrac)
            let pose = NSAffineTransform()
            pose.translateX(by: pivot.x, yBy: pivot.y)
            if abs(dragTiltDeg) > 0.05 { pose.rotate(byDegrees: dragTiltDeg) }
            pose.scaleX(by: squashX, yBy: squashY)
            pose.translateX(by: -pivot.x, yBy: -pivot.y)
            pose.concat()
        }
        if let prev = prevImage, blend < 1 {
            let a = blend
            // Isolate the guide. Weighted source-over alone would dim an
            // opaque overlap to 75% halfway through the transition.
            let cg = NSGraphicsContext.current?.cgContext
            cg?.beginTransparencyLayer(auxiliaryInfo:nil)
            drawFramed(prev, flipped:prevFlipX, alpha:1-a)
            drawFramed(img, flipped:flipX, alpha:a, operation:.plusLighter)
            cg?.endTransparencyLayer()
        } else {
            drawFramed(img, flipped: flipX, alpha: 1.0)
        }
        NSGraphicsContext.restoreGraphicsState()
        drawEmotes()
    }
}
