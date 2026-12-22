import AppKit
import QuartzCore
func info(_ e:AXUIElement,_ key:String)->CFTypeRef?{var x:CFTypeRef?; AXUIElementCopyAttributeValue(e,key as CFString,&x);return x}
func children(_ e:AXUIElement)->[AXUIElement]{info(e,"AXChildren") as? [AXUIElement] ?? []}
func item(_ e:AXUIElement)->String{info(e,"AXTitle") as? String ?? ""}
func panel(_ pid:pid_t)->Bool{
 let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],0) as! [[String:Any]]
 return list.contains { r in
 guard r["kCGWindowOwnerPID"] as? Int==Int(pid), r["kCGWindowLayer"] as? Int==3,let m=r["kCGWindowBounds"] as? NSDictionary,let b=CGRect(dictionaryRepresentation:m) else{return false}
 return b.width>=108 && abs(b.width*13/12-b.height)<2
 }
}
func action(_ p:NSRunningApplication)->Bool{
 let ax=AXUIElementCreateApplication(p.processIdentifier)
 AXUIElementSetMessagingTimeout(ax,0.5)
 guard let bar=info(ax,"AXExtrasMenuBar"),let status=children(bar as! AXUIElement).first, let menu=children(status).first,
 let actions=children(menu).first(where:{item($0)=="互動"}),let sub=children(actions).first,
 let stretch=children(sub).first(where:{item($0)=="伸懶腰"}) else{return false}
 if AXUIElementPerformAction(stretch,"AXPress" as CFString) != .success{return false}
 for _ in 0..<60{
  if (info(status,"AXHelp") as? String ?? "").contains("伸懶腰"){return true}
  usleep(8000)
 }
 return false
}
@main struct Ready {
 @MainActor static func main() async throws {
  let url=URL(fileURLWithPath:CommandLine.arguments[1]).standardizedFileURL
  let times=Int(CommandLine.arguments[2])!
  setbuf(stdout,nil)
  for i in 1...times{
   if let p=NSRunningApplication.runningApplications(withBundleIdentifier:"local.dereqina.pet3d.companion").first{
    guard p.bundleURL?.standardizedFileURL.path==url.path || (CommandLine.arguments.count>3 && String(p.processIdentifier)==CommandLine.arguments[3]) else{exit(2)}
    guard p.terminate() else{exit(3)}
    for _ in 1...120{if p.isTerminated{break};try await Task.sleep(nanoseconds:25000000)}
    guard p.isTerminated else {exit(4)}
    try await Task.sleep(nanoseconds:500000000)
   }
   let conf=NSWorkspace.OpenConfiguration();conf.activates=false
   let start=CACurrentMediaTime()
   let p=try await NSWorkspace.shared.openApplication(at:url,configuration:conf)
   guard p.bundleURL?.standardizedFileURL.path==url.path else{exit(1)}
   var window=0
   var ready=0
   while CACurrentMediaTime()-start<6{
    if panel(p.processIdentifier) {
     if window==0{window=Int((CACurrentMediaTime()-start)*1000)}
     if action(p){ready=Int((CACurrentMediaTime()-start)*1000);break}
    }
    try await Task.sleep(nanoseconds:7500000)
   }
   print("\(i),\(p.processIdentifier),\(window),\(ready)")
   if ready==0{exit(5)}
   try await Task.sleep(nanoseconds:1100000000)
  }
 }
}
