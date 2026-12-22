let p = companion
let display = NSScreen.screens.last!
let area = display.visibleFrame
p.pack = try PetPack(rootURL:URL(fileURLWithPath:CommandLine.arguments[1]))
func panel(_ size:NSSize) -> NSPanel {
    NSPanel(contentRect:NSRect(origin:.zero,size:size),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
}
func petPanel(_ size:NSSize) -> PetChromePanel {
    let window = PetChromePanel(contentRect:NSRect(origin:.zero,size:size), styleMask:[.borderless,.nonactivatingPanel],
                                backing:.buffered, defer:false)
    window.hidesOnDeactivate = false
    window.backgroundColor = .clear
    window.isOpaque = false
    return window
}
p.panel=petPanel(p.panelSize)
p.closePanel=petPanel(NSSize(width:108,height:32))
p.view.companion=p
p.panel.contentView=p.view
p.shielded=false
p.screen=display
p.enterState(.idle,clip:"idle",now:CACurrentMediaTime())
p.nextLifeAt = .infinity
p.nextVisitAt = .infinity
func tick(_ n:Int=1) {
    for _ in 0..<n { p.previousTime=CACurrentMediaTime()-1.0/30; p.tick() }
}
func releaseAt(_ height:CGFloat) {
    let point=CGPoint(x:p.panel.frame.midX,y:p.panel.frame.midY)
    let end=CGPoint(x:point.x,y:point.y+height)
    p.grab(point);p.drag(end);p.release(clicks:1,at:end)
}
