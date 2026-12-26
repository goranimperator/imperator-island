import AppKit

/// Where things sit on a screen. One place for the rules that the island, the status item
/// and the Settings window each needed.
enum ScreenGeometry {
    /// Room left under the menu bar and above the Dock when a window is as tall as the
    /// screen allows.
    private static let verticalMargin: CGFloat = 80

    /// The screen the user is on: the one under the pointer, falling back to the
    /// focused screen. `NSScreen.main` alone put the island on whichever display
    /// owned focus, not the one being used.
    static var active: NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
    }

    /// A point past every screen, measured from the top left as Accessibility does. A window
    /// put there is not seen.
    static var pastEveryScreen: CGPoint {
        CGPoint(x: (NSScreen.screens.map(\.frame.maxX).max() ?? 0) + 200, y: 0)
    }

    /// The tallest a window may be on this screen.
    static func maxWindowHeight(on screen: NSScreen?) -> CGFloat {
        (screen?.visibleFrame.height ?? 900) - verticalMargin
    }

    /// The menu bar's real height on this screen. The visible frame is what the system
    /// itself keeps clear of the bar, so it follows a taller bar or a notch without a
    /// guess; the status bar thickness is only the fallback when the bar hides itself or
    /// something else (a Dock at the top) is what the visible frame is shrunk by.
    static func menuBarHeight(of screen: NSScreen) -> CGFloat {
        let reserved = screen.frame.maxY - screen.visibleFrame.maxY
        if reserved > 0, reserved < 50 { return reserved }
        return max(screen.safeAreaInsets.top, NSStatusBar.system.thickness)
    }
}
