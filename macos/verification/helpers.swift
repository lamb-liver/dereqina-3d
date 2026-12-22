func check(_ ok:Bool,_ name:String) {
    if !ok {print("FAIL",name);exit(1)}
}
func shot(_ label:String) {
    let view=p.view, rect=view.bounds
    let b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(rect.width*2),pixelsHigh:Int(rect.height*2),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    b.size=rect.size
    NSGraphicsContext.saveGraphicsState()
    let context=NSGraphicsContext(bitmapImageRep:b)!
    NSGraphicsContext.current=context
    view.draw(rect)
    NSGraphicsContext.restoreGraphicsState()
    try! b.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:label+".png"))
}
func menu(_ title:String) -> Bool {
    p.contextMenu().items.contains { $0.title.contains(title) }
}
