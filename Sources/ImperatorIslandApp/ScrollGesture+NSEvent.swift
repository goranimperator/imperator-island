import AppKit
import IslandCore

extension ScrollGesture {
    /// Feeds one scroll event: the island and the menu bar read their swipes the same way.
    /// The travel is normalised so its sign means the same physical direction whatever the
    /// natural scrolling setting does to the raw deltas.
    mutating func feed(_ event: NSEvent) -> IslandSwipeAction? {
        feed(
            delta: IslandSwipe.wheelTravel(
                event.scrollingDeltaY,
                inverted: event.isDirectionInvertedFromDevice,
                precise: event.hasPreciseScrollingDeltas
            ),
            at: event.timestamp,
            began: event.phase == .began,
            momentum: event.momentumPhase != []
        )
    }
}
