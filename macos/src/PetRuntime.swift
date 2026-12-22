import AppKit
import QuartzCore

// The test executable supplies isolated inputs before constructing Companion3D.
enum PetRuntime {
    static var defaults = UserDefaults.standard
    static var resources = Bundle.main.resourceURL
    static var cursor: () -> CGPoint = { NSEvent.mouseLocation }
    static var buttons: () -> Int = { NSEvent.pressedMouseButtons }
    static var uptime: () -> Double = { CACurrentMediaTime() }
    static var now: () -> Date = { Date() }
    static var calendar: () -> Calendar = { .current }
    static var random: (ClosedRange<Double>) -> Double = { Double.random(in: $0) }
    static var randomIndex: (Int) -> Int = { Int.random(in: 0..<$0) }
    static var systemReduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var screens: () -> [NSScreen] = { NSScreen.screens }
    static var frontApp: () -> NSRunningApplication? = { NSWorkspace.shared.frontmostApplication }
    static var activityWindows: () -> CFArray? = {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
    }
    static var windows: ((CGWindowID?) -> [(CGWindowID, CGRect)])?
}
