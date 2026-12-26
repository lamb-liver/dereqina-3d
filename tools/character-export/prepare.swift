// Pre-rendered native frames are bottom-aligned. Supersampled captures
// must include all headroom and are downsampled exactly once.
import Foundation
import CoreGraphics
import ImageIO

enum Failure: Error { case arguments, frame(Int), write(Int) }
let args = CommandLine.arguments
guard args.count == 6, let width = Int(args[1]), let height = Int(args[2]),
      let count = Int(args[3]), (1...600).contains(count),
      [width, height].allSatisfy({ (2...2048).contains($0) && $0 % 2 == 0 })
else { throw Failure.arguments }
let input = URL(fileURLWithPath: args[4]), output = URL(fileURLWithPath: args[5])
var sourceSize: CGSize?
for i in 0..<count {
    try autoreleasepool {
        let file = input.appendingPathComponent("\(i).png")
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              CGImageSourceGetType(source) as String? == "public.png",
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int,
              let h = info[kCGImagePropertyPixelHeight] as? Int,
              (w == width && h > 0 && h <= height && h % 2 == 0) || (w == width * 2 && h == height * 2),
              sourceSize == nil || sourceSize == CGSize(width: w, height: h),
              let im = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let color = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: color,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure.frame(i) }
        sourceSize = CGSize(width: w, height: h)
        c.interpolationQuality = .high
        c.draw(im, in: CGRect(x: 0, y: 0, width: width, height: min(height,h)))
        let url = output.appendingPathComponent("\(i).png")
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil),
              let image = c.makeImage() else { throw Failure.write(i) }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw Failure.write(i) }
    }
}
