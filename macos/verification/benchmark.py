"""Measure pack load, offscreen first draw, and first wind draw in fresh processes."""
from pathlib import Path
import subprocess, tempfile

root = Path(__file__).resolve().parents[1]
sources = sorted(str(f) for f in (root/'src').glob('*.swift') if f.name != 'main.swift')
with tempfile.TemporaryDirectory() as d:
    main = Path(d)/'main.swift'
    exe = Path(d)/'runner'
    main.write_text("""import AppKit
import QuartzCore

let prefs = UserDefaults(suiteName:"local.dereqina.bench."+UUID().uuidString)!
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
PetRuntime.defaults = prefs
PetRuntime.resources = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
let p = Companion3D()
let t = CACurrentMediaTime()
p.pack = try PetPack(rootURL: URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("pack"))
let initTime = CACurrentMediaTime()-t
p.panel = NSPanel(contentRect:NSRect(origin:.zero,size:p.panelSize),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
p.view.companion = p
p.panel.contentView = p.view
p.shielded = false
p.enterState(.idle,clip:"idle",now:CACurrentMediaTime())
let image=NSImage(size:p.panelSize)
image.lockFocus()
p.view.draw(p.view.bounds)
image.unlockFocus()
precondition(p.pack.hasPoses && p.view.currentImage != nil)
let first = CACurrentMediaTime()-t
let drag = CACurrentMediaTime()
let wind=p.pack.clip("wind")
p.view.setFrameSample(DisplaySample(clip:wind,index:0,flipped:false))
image.lockFocus()
p.view.draw(p.view.bounds)
image.unlockFocus()
print(initTime*1000,first*1000,(CACurrentMediaTime()-drag)*1000)
""")
    subprocess.run(['swiftc','-O','-target','arm64-apple-macos13.0',*sources,str(main),'-o',str(exe)],check=True)
    print('輪次,素材初始化ms,含待機首繪ms,拖曳片段首次取用與繪圖ms')
    for i in range(20):
        row = subprocess.check_output([str(exe)],cwd=root,text=True,timeout=30).splitlines()[-1]
        print(i+1,*(round(float(x),2) for x in row.split()),sep=",",flush=True)
