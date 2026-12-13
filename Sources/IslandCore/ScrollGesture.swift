import CoreGraphics
import Foundation

/// One scroll gesture read from many events. Travel adds up until it crosses the
/// threshold, the gesture fires once, and the rest of it is ignored until the fingers
/// start a new one. The island and the menu bar both read their swipes through this,
/// so the two cannot drift apart again.
public struct ScrollGesture: Sendable {
    /// A pause this long between events ends a gesture.
    public static let gap: TimeInterval = 0.35

    private var travel: CGFloat = 0
    private var lastEventAt: TimeInterval?
    private var consumed = false

    public init() {}

    /// Feeds one event and returns the gesture when it completes.
    ///
    /// - Parameters:
    ///   - delta: travel in points from `IslandSwipe.wheelTravel`, positive for fingers up.
    ///   - time: the event's timestamp, in seconds.
    ///   - began: the first event of a trackpad gesture, which always starts afresh.
    ///   - momentum: inertia after the fingers lifted. It never counts and never keeps a
    ///     gesture alive: the action belongs to the fingers, not to the coast after them.
    public mutating func feed(
        delta: CGFloat,
        at time: TimeInterval,
        began: Bool = false,
        momentum: Bool = false
    ) -> IslandSwipeAction? {
        if momentum { return nil }
        if began || lastEventAt.map({ time - $0 > Self.gap }) ?? true {
            travel = 0
            consumed = false
        }
        lastEventAt = time
        guard !consumed else { return nil }
        travel += delta
        guard let action = IslandSwipe.action(accumulated: travel) else { return nil }
        travel = 0
        consumed = true
        return action
    }

    /// Drops the travel so far without ending the gesture: the pointer left the area
    /// the gesture belongs to. A gesture that already fired stays fired.
    public mutating func dropTravel() {
        travel = 0
    }
}
