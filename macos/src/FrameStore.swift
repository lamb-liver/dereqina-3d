import AppKit
import ImageIO

/// Native or prefiltered pixels for one bundled canvas. Only the main thread uses it.
final class FrameStore {
    struct Frame {
        let image: CGImage
        // Coordinates in the full, unmirrored bitmap, measured from the lower left.
        let x, y: Int
        var cost: Int { image.bytesPerRow * image.height }
    }

    private enum Entry {
        case direct(Frame)
        case packed(NSData, width: Int, height: Int, stride: Int, x: Int, y: Int)

        init(_ frame: Frame, compress: Bool) {
            let image = frame.image
            if compress, let source = image.dataProvider?.data, CFDataGetLength(source) == frame.cost,
               let data = try? (source as NSData).compressed(using: .lz4), data.length < frame.cost {
                self = .packed(data, width: image.width, height: image.height,
                               stride: image.bytesPerRow, x: frame.x, y: frame.y)
            } else {
                self = .direct(frame)
            }
        }

        var cost: Int {
            switch self {
            case .direct(let frame): return frame.cost
            case .packed(let data, _, _, _, _, _): return data.length
            }
        }

        func load() -> Frame? {
            switch self {
            case .direct(let frame): return frame
            case let .packed(data, w, h, stride, x, y):
                guard let raw = try? data.decompressed(using: .lz4), raw.length == stride * h,
                      let provider = CGDataProvider(data: raw as CFData),
                      let space = CGColorSpace(name: CGColorSpace.sRGB),
                      let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                          bytesPerRow: stride, space: space,
                          bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue),
                          provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
                else { return nil }
                return Frame(image: image, x: x, y: y)
            }
        }
    }

    private struct Key: Hashable {
        let clip: String
        let index: Int
        var walking: Bool { clip == "walk" || clip == "rightwalk" }
        var loops: Bool { clip == "idle" || walking }
    }
    // During crossfades keep the native filtered endpoints, before scaling
    // and opacity. These are short lived and count against the same budget.
    typealias FilteredImage = (image: NSImage, inset: CGFloat)
    private var endpoints: [(input: NSImage, output: FilteredImage, cost: Int)] = []

    func filtered(_ input: NSImage) -> FilteredImage? {
        guard let index = endpoints.firstIndex(where: { $0.input === input }) else { return nil }
        let hit = endpoints.remove(at: index)
        endpoints.append(hit)
        return hit.output
    }

    func remember(_ input: NSImage, filtered: FilteredImage, cost: Int) {
        while !endpoints.isEmpty && (endpoints.count >= 2 || bytes + cost > Self.limit) {
            bytes -= endpoints.removeFirst().cost
        }
        if bytes + cost <= Self.limit {
            endpoints.append((input, filtered, cost))
            bytes += cost
        }
    }

    private weak var pack: PetPack?
    private var pixels = CGSize.zero
    private var frames: [Key:Entry] = [:]
    private var transitions: [Key] = []
    private(set) var bytes = 0
    static let limit = 36 * 1024 * 1024

    func clear() {
        endpoints.removeAll()
        frames.removeAll()
        transitions.removeAll()
        bytes = 0
        pack = nil
    }

    func frame(_ sample: DisplaySample, pack: PetPack, pixels: CGSize,
               render: () -> Frame?) -> Frame? {
        if self.pack !== pack || self.pixels != pixels {
            clear()
            self.pack = pack
            self.pixels = pixels
        }
        let key = Key(clip: sample.clip.spec.id, index: sample.index)
        if let hit = frames[key] { return hit.load() ?? render() }
        guard let frame = render() else { return nil }
        // At 360 and 432 px the seven clips can exceed 36 MiB. Keep the
        // short walking loops directly displayable and pack the other pixels.
        let entry = Entry(frame, compress: pixels.width > 340 && !key.walking)
        let cost = entry.cost
        guard cost <= Self.limit else { return frame }
        // Keep a stable subset when a full round trip exceeds the budget.
        // Never let a start/stop sequence flush the idle or walking loops.
        while key.loops && bytes + cost > Self.limit, let removed = transitions.popLast() {
            if let old = frames.removeValue(forKey: removed) { bytes -= old.cost }
        }
        guard bytes + cost <= Self.limit else { return frame }
        frames[key] = entry
        if !key.loops { transitions.append(key) }
        bytes += cost
        return frame
    }

    // Filter and scale the full image first. Keep a two-pixel border and copy
    // into independent storage: cropping a CGImage would retain the whole bitmap.
    static func compactFrame(_ source: CGContext) -> Frame? {
        guard let data = source.data, let space = source.colorSpace, source.bitsPerPixel == 32 else { return nil }
        let w = source.width, h = source.height
        var left = w, top = h, right = 0, bottom = 0
        for y in 0..<h {
            let row = data.advanced(by: y * source.bytesPerRow).assumingMemoryBound(to: UInt32.self)
            var x = 0
            while x < w && row[x] == 0 { x += 1 }
            if x == w { continue }
            left = min(left, x)
            x = w
            while row[x - 1] == 0 { x -= 1 }
            right = max(right, x)
            top = min(top, y)
            bottom = y + 1
        }
        guard right > left else { return source.makeImage().map { Frame(image: $0, x: 0, y: 0) } }
        left = max(0, left - 2)
        right = min(w, right + 2)
        top = max(0, top - 2)
        bottom = min(h, bottom + 2)
        let width = right - left, height = bottom - top
        guard let output = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                  bytesPerRow: (width * 4 + 63) & ~63, space: space, bitmapInfo: source.bitmapInfo.rawValue),
              let destination = output.data else { return nil }
        for y in 0..<height {
            memcpy(destination.advanced(by: y * output.bytesPerRow),
                   data.advanced(by: (top + y) * source.bytesPerRow + left * 4), width * 4)
        }
        return output.makeImage().map { Frame(image: $0, x: left, y: h - bottom) }
    }

    // Decode once into the caller's surface. Asking NSImage for a CGImage
    // here can keep a second full-size representation on the loaded clip.
    static func sourceImage(_ sample: DisplaySample, pack: PetPack) -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let data = pack.frameData(sample.clip.spec.id, at: sample.index),
              let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }

    static func nativeFrame(_ sample: DisplaySample, pack: PetPack, compact: Bool = false) -> CGImage? {
        return autoreleasepool {
            guard let input = sourceImage(sample, pack: pack),
                  input.width == 288, input.height == 312,
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: input.width, height: input.height,
                    bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
            else { return nil }
            context.setBlendMode(.copy)
            context.draw(input, in: CGRect(x:0,y:0,width:input.width,height:input.height))
            if compact, let result = insetImage(context, padding: 0) { return result }
            return context.makeImage()
        }
    }

    // Strip equal transparent margins so the layer can center the original pixels.
    // CGImage.cropping retains the full backing store. Copy only the kept columns.
    static func insetImage(_ source: CGContext, padding: Int = 4) -> CGImage? {
        guard let data = source.data, let space = source.colorSpace else { return nil }
        let width = source.width
        var inset = width / 2
        for y in 0..<source.height {
            let row = data.advanced(by: y * source.bytesPerRow).assumingMemoryBound(to: UInt32.self)
            var x = 0
            while x < inset && row[x] == 0 && row[width - 1 - x] == 0 { x += 1 }
            inset = x
            if inset == 0 { return nil }
        }
        // A 16-pixel multiple keeps BGRA rows aligned to 64 bytes.
        inset = max(0, inset - padding)
        inset -= inset % 8
        let kept = width - 2 * inset
        guard inset > 0, kept > 0,
              let output = CGContext(data: nil, width: kept, height: source.height,
                  bitsPerComponent: 8, bytesPerRow: kept * 4, space: space,
                  bitmapInfo: source.bitmapInfo.rawValue),
              let destination = output.data else { return nil }
        for y in 0..<source.height {
            memcpy(destination.advanced(by: y * output.bytesPerRow),
                   data.advanced(by: y * source.bytesPerRow + inset * 4), kept * 4)
        }
        return output.makeImage()
    }
}
