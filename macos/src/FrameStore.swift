import AppKit
import ImageIO

/// Decoded pixels for the bundled 144 pt view only. Used on the main thread.
/// An instance belongs to one view. A new pack or backing scale invalidates all keys.
final class FrameStore {
    private struct Key: Hashable {
        let clip: String
        let index: Int
    }
    private weak var pack: PetPack?
    private var scale: CGFloat = 0
    private var frames: [Key:CGImage] = [:]
    private var order: [Key] = []
    private(set) var bytes = 0
    static let limit = 32 * 1024 * 1024

    func clear() {
        frames.removeAll()
        order.removeAll()
        bytes = 0
        pack = nil
    }

    func frame(_ sample: DisplaySample, pack: PetPack, scale: CGFloat,
               thumbnail: () -> CGImage?) -> CGImage? {
        if self.pack !== pack || self.scale != scale {
            clear()
            self.pack = pack
            self.scale = scale
        }
        let id = sample.clip.spec.id
        let key = Key(clip: id, index: sample.index)
        if let hit = frames[key] { return hit }
        let image: CGImage?
        if scale == 1 {
            image = thumbnail()
        } else {
            image = Self.nativeFrame(sample, pack: pack, compact: true)
        }
        guard let image else { return nil }
        let cost = image.bytesPerRow * image.height
        guard cost <= Self.limit else { return image }
        // The stock 210 frames fit. Still enforce the byte bound on replacement data.
        while bytes + cost > Self.limit && !order.isEmpty {
            let removed = order.removeFirst()
            if let old = frames.removeValue(forKey: removed) {
                bytes -= old.bytesPerRow * old.height
            }
        }
        frames[key] = image
        order.append(key)
        bytes += cost
        return image
    }

    static func nativeFrame(_ sample: DisplaySample, pack: PetPack, compact: Bool = false) -> CGImage? {
        guard let data = pack.frameData(sample.clip.spec.id, at: sample.index) else { return nil }
        return autoreleasepool {
            let options = [kCGImageSourceShouldCache:false] as CFDictionary
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let input = CGImageSourceCreateImageAtIndex(source, 0, options),
                  input.width == 288, input.height == 312,
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: input.width, height: input.height,
                    bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
            else { return nil }
            context.setBlendMode(.copy)
            context.draw(input, in: CGRect(x:0,y:0,width:input.width,height:input.height))
            if compact, let result = trimmedImage(context) { return result }
            return context.makeImage()
        }
    }

    // Strip equal transparent margins so the layer can center the original pixels.
    // CGImage.cropping retains the full backing store. Copy only the kept columns.
    private static func trimmedImage(_ source: CGContext) -> CGImage? {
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
