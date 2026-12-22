import AppKit
import IslandCore
import SwiftUI
import os

/// The island's window. It can take the keyboard and closes on Escape. The menu bar panel is
/// the brandbook's own class (6.1), which closes on Escape the same way.
final class IslandPanel: NSPanel {
    /// The key code of Escape (`kVK_Escape`).
    private static let escapeKeyCode: UInt16 = 53

    var onEscape: (() -> Void)?
    var onScrollClose: (() -> Void)?
    var onScrollExpand: (() -> Void)?
    /// Offered every scroll event first. True means a row swipe took it.
    var onRowSwipe: ((NSEvent) -> Bool)?

    /// Without these two private answers the glass of a window in a background app is drawn
    /// flat and frosted. BrandBook section 24.2 has the why and the measurements. If a later
    /// macOS stops asking, the glass falls back to the frosted look and nothing else breaks.
    @objc(_hasActiveAppearance) func islandHasActiveAppearance() -> Bool { true }
    @objc(_hasActiveAppearanceIgnoringKeyFocus) func islandHasActiveAppearanceIgnoringKeyFocus() -> Bool { true }

    private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "hit")

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == Self.escapeKeyCode {
            onEscape?()
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    /// Every click that reaches the window at all. A click that is missing from here did
    /// not reach the island, and one that stops here was swallowed by the hit test.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            logger.info(
                "panel got mouseDown \(Int(event.locationInWindow.x)),\(Int(event.locationInWindow.y)) ignoresMouse \(self.ignoresMouseEvents, privacy: .public)"
            )
        }
        if event.type == .scrollWheel, onRowSwipe?(event) == true { return }
        super.sendEvent(event)
    }

    /// One swipe is dozens of events. The action must fire once per gesture, and the
    /// inertia after the fingers lift must never fire it again; `ScrollGesture` holds
    /// that rule, the same one the menu bar reads its swipes through.
    private var scroll = ScrollGesture()

    /// Two finger swipe on the island. Normalised so the sign always means the
    /// same physical direction, whatever the natural scrolling setting does to the
    /// raw deltas: swipe up dismisses, swipe down opens the list.
    override func scrollWheel(with event: NSEvent) {
        switch scroll.feed(event) {
        case .dismiss: onScrollClose?()
        case .expand: onScrollExpand?()
        case nil: break
        }
        super.scrollWheel(with: event)
    }
}

/// The island lives in a non activating panel, so the first click into it usually
/// only brings the window forward and never reaches SwiftUI. Answering yes here
/// delivers that first click to the hosted content, which is what makes one click
/// open the app instead of two.
final class IslandHostingView: NSHostingView<IslandView> {
    /// True while the island shows the pill. Clicks are only taken over in that state;
    /// the list's rows and the Clear all button stay SwiftUI buttons.
    var isCollapsed: () -> Bool = { false }
    var isExpanded: () -> Bool = { false }
    var onPillClick: (Int) -> Void = { _ in }

    private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "hit")

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Nil outside the visible form. Say no here and the click is not ours at all, which
    /// is what lets a click on the transparent corner of the window reach the app
    /// behind instead of landing on an invisible island.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = superview.map { convert(point, from: $0) } ?? point
        let inside = IslandHitShape.contains(point: local, in: bounds, expanded: isExpanded(), flipped: isFlipped)
        // Only clicks are logged. hitTest also runs for pointer moves, and one line per
        // move would bury the thing this log exists to show.
        if NSApp.currentEvent?.type == .leftMouseDown {
            logger.info("hitTest \(inside ? "accepted" : "refused", privacy: .public) at \(Int(local.x)),\(Int(local.y)) in \(Int(self.bounds.width))x\(Int(self.bounds.height))")
        }
        guard inside else { return nil }
        return super.hitTest(point)
    }

    /// `NSEvent.clickCount` is the only reliable reading of a double click. A SwiftUI
    /// tap gesture sees a sequence of taps and decides for itself when it is done,
    /// which turned a fast double click into one open instead of the list.
    override func mouseDown(with event: NSEvent) {
        guard isCollapsed() else {
            super.mouseDown(with: event)
            return
        }
        onPillClick(event.clickCount)
    }
}
