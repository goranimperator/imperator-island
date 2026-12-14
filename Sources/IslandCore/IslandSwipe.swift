import CoreGraphics

public enum IslandSwipeAction: Equatable, Sendable {
    case dismiss
    case expand
}

/// Turns raw scroll deltas into the two island gestures. AppKit inverts the deltas
/// when the user turns on natural scrolling, so the sign only means a physical
/// direction after `isDirectionInvertedFromDevice` has been compensated.
public enum IslandSwipe {
    /// Points of accumulated travel before a gesture counts. Small enough to feel
    /// immediate, large enough that a stray two line wheel tick does nothing.
    public static let threshold: CGFloat = 40

    /// Positive means the fingers moved up, independent of the natural scrolling
    /// setting: AppKit negates deltas when the preference is on, so negating again
    /// restores the hardware direction.
    public static func fingerDelta(_ deltaY: CGFloat, inverted: Bool) -> CGFloat {
        inverted ? -deltaY : deltaY
    }

    /// The wheel is not a trackpad: one notch carries about three points and no phase,
    /// so each notch is counted as ten points and two or three of them make a gesture
    /// instead of the fifteen a trackpad needs.
    public static func wheelTravel(_ deltaY: CGFloat, inverted: Bool, precise: Bool) -> CGFloat {
        let travel = fingerDelta(deltaY, inverted: inverted)
        return precise ? travel : travel * 10
    }

    /// Swipe up dismisses the island. Swipe down expands it, the same result as a
    /// click on the pill, for people who never want to reach for the pointer.
    public static func action(accumulated: CGFloat) -> IslandSwipeAction? {
        if accumulated >= threshold { return .dismiss }
        if accumulated <= -threshold { return .expand }
        return nil
    }

    /// How far a press has to travel down the menu bar, or down from the status item,
    /// before its release counts as a swipe.
    public static let swipeDistance: CGFloat = 12

    /// The press and drag swipe: released at least `swipeDistance` lower than it
    /// started, and more down than sideways. Screen coordinates, so y grows upwards.
    /// The menu bar and the status item both ask this, so they agree on what a swipe is.
    public static func isDownSwipe(from start: CGPoint, to end: CGPoint) -> Bool {
        let sideways = abs(end.x - start.x)
        let down = start.y - end.y
        return down >= swipeDistance && sideways < down
    }

    /// Movement below this is hand jitter on a click, not a drag.
    public static let dragSlop: CGFloat = 4

    /// Whether a pointer has travelled far enough from where a press began to count as a
    /// drag: more than `dragSlop` in either direction.
    public static func hasMoved(from start: CGPoint, to end: CGPoint) -> Bool {
        abs(end.x - start.x) > dragSlop || abs(end.y - start.y) > dragSlop
    }
}
