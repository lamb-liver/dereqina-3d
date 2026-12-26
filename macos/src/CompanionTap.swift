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
        case .head, .beret: break
        case .leftShoe,.rightShoe: if quiet { respond("!",.systemOrange) }
        case .shoulder: if quiet { respond("✦",.systemTeal) }
        case .coat: if quiet { respond("♪",.systemPink) }
        }
        if seat != nil { standAt = max(standAt,PetRuntime.uptime()+6) }
        pendingTap = zone
        pendingDialogue = pack.characterZones.isEmpty || grabbedDialogue.isEmpty ? zone.name : grabbedDialogue
        let timer = Timer(timeInterval:NSEvent.doubleClickInterval,repeats:false) { [weak self] _ in
            self?.confirmTap()
        }
        singleTap = timer
        RunLoop.main.add(timer,forMode:.common)
    }
}
