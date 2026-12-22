// Inject geometry only. No display settings or foreground applications are changed.
func verifyPresentationRouting() {
    let main = CGRect(x:0, y:0, width:1920, height:1080)
    let neighbors = [
        CGRect(x:-1080, y:-477, width:1080, height:1920),
        CGRect(x:1920, y:210, width:1440, height:900),
        CGRect(x:300, y:-1440, width:2560, height:1440),
        CGRect(x:-300, y:1080, width:3840, height:2160)
    ]
    for other in neighbors {
        for (layer, inset) in [(0,0), (0,5), (5,0)] {
            let displays = [main, other]
            var session = PlaySession()
            var movie = ActivityWindow(pid:42, bounds:other.insetBy(dx:0,dy:CGFloat(inset)),
                                       opaque:true, game:false, id:91, layer:layer)
            let game = ActivityWindow(pid:43, bounds:main.insetBy(dx:80,dy:80), opaque:true, game:true, id:92)
            func route(_ front: pid_t?, _ windows: [ActivityWindow], avoid: Bool = true,
                       quiet: pid_t? = nil, fits: [Bool] = [true,true]) -> GameShield.Destination {
                let included = windows.filter {
                    session.includeWindow($0, front:front ?? quiet, frontIsSystem:false, displays:displays)
                }
                return session.destination(front:front, activeGame:front == game.pid, windows:included,
                    displays:displays, fits:fits, preferred:1, now:5, avoidFullscreen:avoid, quietPID:quiet)
            }
            check(route(42,[movie]) == .rest(0), "presentation on adjacent screen")
            check(route(50,[movie]) == .rest(0), "working on another screen keeps presentation protected")
            check(route(50,[movie],fits:[false,true]) == .hidden, "no suitable refuge")
            check(route(43,[movie,game]) == .hidden, "game and presentation block both")
            check(route(nil,[movie]) == .rest(0), "presentation survives game exit and focus gap")
            check(route(nil,[movie,game],quiet:42) == .hidden, "quiet full screen remains occupied")
            check(route(nil,[movie],quiet:42) == .normal, "explicit quiet rule wins for its own display")
            check(route(42,[movie]) == .rest(0), "presentation tracked after quiet rule removal")
            check(route(43,[game,movie],avoid:false) == .rest(1), "game still protected without movie avoidance")
            check(route(42,[movie]) == .rest(0), "fullscreen avoidance restored")
            movie.onScreen = false
            check(route(50,[movie]) == .normal, "off-Space presentation releases screen")
            movie.onScreen = true
            check(route(50,[movie]) == .normal, "old presentation identity expired")
            check(route(42,[movie]) == .rest(0), "new presentation")
            let reuse = ActivityWindow(pid:88, bounds:other, opaque:true, game:false, id:movie.id, layer:layer)
            check(route(50,[reuse]) == .normal, "window number reused by other owner")
            check(route(42,[movie]) == .rest(0), "presentation restarts")
            let small = ActivityWindow(pid:42, bounds:other.insetBy(dx:80,dy:80), opaque:true,
                                       game:false, id:movie.id, layer:layer)
            check(route(50,[small]) == .normal && route(50,[movie]) == .normal, "exit fullscreen clears session")
        }
    }
    print("PASS 4 display layouts × 3 window geometries, focus, games, quiet rule, Space and window reuse")
}
verifyPresentationRouting()
