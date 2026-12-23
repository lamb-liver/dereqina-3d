import AppKit
import QuartzCore

// This child only draws. Mouse events and accessibility stay on the pet view.
final class FrameCanvas: NSView {
    static let nativeSize = CGSize(width: 144, height: 156)
    private let store = FrameStore()
    private let sprite = makeLayer()
    private let shadeLayer = makeLayer()
    private var shadowKey: [CGFloat] = []

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override var wantsUpdateLayer: Bool { true }

    private static func makeLayer() -> CALayer {
        let layer = CALayer()
        let keys = ["contents", "opacity", "transform", "position", "bounds", "contentsScale"]
        layer.actions = Dictionary(uniqueKeysWithValues: keys.map { ($0, NSNull() as CAAction) })
        layer.magnificationFilter = .linear
        layer.minificationFilter = .linear
        return layer
    }

    func clearFrames() {
        store.clear()
        shadowKey = []
    }

    private func drawImage(_ bounds: CGRect, scale: CGFloat, _ draw: () -> Void) -> CGImage? {
        let pixelsWide = Int((bounds.width * scale).rounded())
        let pixelsHigh = Int((bounds.height * scale).rounded())
        guard pixelsWide > 0, pixelsHigh > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixelsWide, height: pixelsHigh,
                bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        draw()
        return context.makeImage()
    }

    override func updateLayer() {
        guard let view = superview as? Pet3DView, let parent = layer, let window else { return }
        let scale = window.backingScaleFactor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        if sprite.superlayer !== parent {
            parent.addSublayer(shadeLayer)
            parent.addSublayer(sprite)
        }
        if sprite.contentsScale != scale || sprite.bounds != bounds {
            sprite.contentsGravity = scale == 2 ? .center : .resize
            for child in [shadeLayer, sprite] {
                child.bounds = bounds
                child.position = CGPoint(x: bounds.midX, y: bounds.midY)
                child.contentsScale = scale
            }
            clearFrames()
        }

        guard view.currentImage != nil else {
            shadeLayer.contents = nil
            sprite.contents = nil
            shadowKey = []
            return
        }
        autoreleasepool {
            if let frame = directFrame(view, scale: scale) {
                let key = [view.shadowYFrac, view.shadowAlpha, view.shadowWidthScale, view.shadowHeightScale]
                if key != shadowKey {
                    shadeLayer.contents = drawImage(bounds, scale: scale) { view.drawContactShadow() }
                    shadowKey = key
                }
                let transform = view.flipX ? CATransform3DMakeScale(-1, 1, 1) : CATransform3DIdentity
                if !CATransform3DEqualToTransform(sprite.transform, transform) { sprite.transform = transform }
                if sprite.contents as AnyObject? !== frame { sprite.contents = frame }
            } else {
                // Blends and effects already include the shadow. Swap both layers atomically.
                guard let frame = drawImage(bounds, scale: scale, { view.paintFrame(bounds) }) else { return }
                shadeLayer.contents = nil
                shadowKey = []
                sprite.transform = CATransform3DIdentity
                sprite.contents = frame
            }
        }
    }

    private func directFrame(_ view: Pet3DView, scale: CGFloat) -> CGImage? {
        guard bounds.size == Self.nativeSize, scale == 1 || scale == 2, let (sample, pack) = view.uprightSample else { return nil }
        let image = sample.clip.images[sample.index]
        // Other upright poses are already at native resolution on Retina.
        // Present them once without displacing recurring frames.
        if !PetPack.gaitSet.contains(sample.clip.spec.id) {
            guard scale == 2, sample.clip.spec.width == 288, sample.clip.spec.height == 312 else { return nil }
            return FrameStore.nativeFrame(sample, pack: pack)
        }
        return store.frame(sample, pack: pack, scale: scale) {
            drawImage(bounds, scale: 1) {
                image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)
            }
        } ?? image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}
