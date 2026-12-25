import AppKit

// Pointer, keyboard, and accessibility routing. Drawing stays in Pet3DView.swift.
extension Pet3DView {
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func keyDown(with event: NSEvent) {
        guard let pet = companion else { super.keyDown(with: event); return }
        switch event.charactersIgnoringModifiers {
        case "h", "H": pet.toggleHideShow()
        case "p", "P": pet.toggleLockClickThrough()
        case "+", "=": pet.requestWidth(pet.widthPt + 1)
        case "-", "_": pet.requestWidth(pet.widthPt - 1)
        case "g", "G": pet.doGreeting()
        case "q", "Q": pet.quitApp()
        default: super.keyDown(with: event)
        }
    }
    private func screenPoint(_ event: NSEvent) -> CGPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? PetRuntime.cursor()
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .menuButton }
    override func accessibilityLabel() -> String? { "德蕾琪娜 3D 選單" }
    override func isAccessibilityEnabled() -> Bool { companion?.canOpenPetMenu == true }
    override func accessibilityPerformShowMenu() -> Bool {
        guard let companion, companion.canOpenPetMenu else { return false }
        companion.openPetMenu()
        return true
    }
    override func accessibilityPerformPress() -> Bool { accessibilityPerformShowMenu() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect:.zero, options:[.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner:self, userInfo:nil))
    }
    override func mouseMoved(with event: NSEvent) {
        companion?.updateHit(at: screenPoint(event))
    }

    override func mouseDown(with event: NSEvent) {
        let point = screenPoint(event)
        guard let companion, companion.acceptsPointer(at: point) else { return }
        if event.modifierFlags.contains(.control) { companion.openPetMenu(event: event) }
        else { companion.grab(point, clicks:event.clickCount) }
    }
    override func mouseDragged(with event: NSEvent) { companion?.drag(screenPoint(event)) }
    override func mouseUp(with event: NSEvent) { companion?.release(clicks: event.clickCount, at: screenPoint(event)) }
    override func rightMouseDown(with event: NSEvent) {
        guard let companion, companion.acceptsPointer(at: screenPoint(event)) else { return }
        companion.openPetMenu(event: event)
    }
}
