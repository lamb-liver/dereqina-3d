import AppKit

extension Companion3D {
    func tap(_ count: Int, zone: PetTouch) {
        if count == 2 {
            tapRepeat.reset()
            if pack.stretchEnabled {
                triggerAction("stretch")
                respond("✦",.systemOrange)
            }
            return
        }
        switch zone {
        case .head: respond("♥",.systemPink)
        case .beret: respond("✦",.systemTeal)
        case .leftShoe,.rightShoe: respond("!",.systemOrange)
        case .shoulder: respond("✦",.systemTeal)
        case .coat: respond("♪",.systemPink)
        }
        if seat != nil { standAt = max(standAt,PetRuntime.uptime()+6) }
        pendingTap = zone
        let timer = Timer(timeInterval:NSEvent.doubleClickInterval,repeats:false) { [weak self] _ in
            self?.confirmTap()
        }
        singleTap = timer
        RunLoop.main.add(timer,forMode:.common)
    }
}
