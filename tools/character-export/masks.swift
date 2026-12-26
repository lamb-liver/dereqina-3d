// Read one clip in numeric order. Emit raw 2x2 coverage masks, top row first.
// Usage: swift masks.swift <frame directory> <count> <raw output>
import Foundation
import CoreGraphics
import ImageIO

enum Problem: Error { case invalidArguments, invalidFrame(Int), emptyFrame(Int) }
guard CommandLine.arguments.count == 4, let count = Int(CommandLine.arguments[2]),
      (1...600).contains(count) else { throw Problem.invalidArguments }
let dir = URL(fileURLWithPath:CommandLine.arguments[1])
// A pack may reserve extra space above the character. Keep 2x2 mask cells
// aligned, and require all frames of this clip to match the first one.
guard let firstSource = CGImageSourceCreateWithURL(dir.appendingPathComponent("0.png") as CFURL, nil),
      let header = CGImageSourceCopyPropertiesAtIndex(firstSource, 0, nil) as? [CFString: Any],
      let w = header[kCGImagePropertyPixelWidth] as? Int,
      let h = header[kCGImagePropertyPixelHeight] as? Int,
      (2...2048).contains(w), (2...2048).contains(h), w % 2 == 0, h % 2 == 0
else { throw Problem.invalidFrame(0) }
var planes=Data(), edges=[Int](), specks=[Int]()
var first=[UInt8](), prev=[UInt8]()
var adjacent=[Double]()
func mae(_ a:[UInt8], _ b:[UInt8]) -> Double {
    var sum=0
    for j in a.indices { sum += abs(Int(a[j])-Int(b[j])) }
    return Double(sum)/Double(a.count)
}
for i in 0..<count {
    try autoreleasepool {
        let url=dir.appendingPathComponent("\(i).png")
        guard let source=CGImageSourceCreateWithURL(url as CFURL,nil),
              let image=CGImageSourceCreateImageAtIndex(source,0,nil), image.width==w, image.height==h,
              let context=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let data=context.data else { throw Problem.invalidFrame(i) }
        context.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        let pixels=Array(UnsafeBufferPointer(start:data.assumingMemoryBound(to:UInt8.self),count:w*h*4))
        var border=false, isolated=0, opaque=false
        for y in stride(from:0,to:h,by:2) {
            for x in stride(from:0,to:w,by:2) {
                let k=(y*w+x)*4+3
                let top=Int(pixels[k])+Int(pixels[k+4])
                let bottom=Int(pixels[k+w*4])+Int(pixels[k+w*4+4])
                let alpha=UInt8((top+bottom+2)/4)
                planes.append(alpha)
                if alpha>24 { opaque=true }
            }
        }
        guard opaque else { throw Problem.emptyFrame(i) }
        for y in 0..<h {
            for x in 0..<w {
                let k=(y*w+x)*4+3
                if pixels[k]<=24 { continue }
                if x==0 || y==0 || y==h-1 || x==w-1 { border=true; continue }
                if [-w-1,-w,-w+1,-1,1,w-1,w,w+1].allSatisfy({pixels[k+4*$0]<=24}) { isolated+=1 }
            }
        }
        if border { edges.append(i) }
        if isolated>0 { specks.append(i) }
        if i==0 { first=pixels } else { adjacent.append(mae(prev,pixels)) }
        prev=pixels
    }
}
try planes.write(to:URL(fileURLWithPath:CommandLine.arguments[3]),options:.withoutOverwriting)
let report:[String:Any]=["edgeFrames":edges,"isolatedPixelFrames":specks,"endToStartMAE":mae(prev,first),
    "medianAdjacentMAE":adjacent.isEmpty ? 0 : adjacent.sorted()[adjacent.count/2],"peakAdjacentMAE":adjacent.max() ?? 0]
print(String(decoding:try JSONSerialization.data(withJSONObject:report,options:.sortedKeys),as:UTF8.self))
