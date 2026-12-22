import AppKit
import IslandCore

/// Reads two finger sideways swipes on the open list and hands them to the row under the
/// fingers. The panel offers it every scroll event before any view sees one; it answers
/// true for the events it takes, so a sideways swipe never reaches the scroll view, and
/// false for the rest, so a vertical scroll moves the list as it always did.
@MainActor
final class RowSwipeInput {
    private var lock = SwipeAxisLock()
    private var activeRow: IslandModel.Item.ID?
    /// The coast after a swipe belongs to it too, and must not scroll the list.
    private var swallowMomentum = false
    private var began = false

    func handle(_ event: NSEvent, model: IslandModel, in view: NSView) -> Bool {
        guard model.phase == .expanded, event.hasPreciseScrollingDeltas else { return false }
        if event.momentumPhase != [] {
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                defer { swallowMomentum = false }
                return swallowMomentum
            }
            return swallowMomentum
        }
        // A wheel without phases never says that a gesture ended, so the lock would hold for good.
        if event.phase == [] || event.phase.contains(.mayBegin) { return false }
        if event.phase.contains(.began) {
            lock.reset()
            activeRow = nil
            began = false
            swallowMomentum = false
        }
        // Fingers moving left is positive, whatever the natural scrolling setting does to
        // the raw delta: the same rule the vertical swipe is read by.
        let dx = IslandSwipe.fingerDelta(event.scrollingDeltaX, inverted: event.isDirectionInvertedFromDevice)
        let dy = event.scrollingDeltaY
        if lock.axis == nil {
            lock.feed(dx: dx, dy: dy)
            if lock.axis == .horizontal, activeRow == nil {
                activeRow = model.rowID(at: Self.point(of: event, in: view))
            }
        }
        let ends = event.phase.contains(.ended) || event.phase.contains(.cancelled)
        guard lock.axis == .horizontal, let row = activeRow else {
            if ends { reset() }
            return false
        }
        if !began {
            began = true
            model.swipeBegan(row)
        }
        model.swipeMoved(row, by: dx, at: event.timestamp)
        if ends {
            model.swipeEnded(row)
            swallowMomentum = true
            reset()
        }
        return true
    }

    private func reset() {
        lock.reset()
        activeRow = nil
        began = false
    }

    /// Where the event is, in the coordinates SwiftUI reports row frames in: from the
    /// top left of the hosting view.
    static func point(of event: NSEvent, in view: NSView) -> CGPoint {
        let local = view.convert(event.locationInWindow, from: nil)
        return CGPoint(x: local.x, y: view.isFlipped ? local.y : view.bounds.height - local.y)
    }
}
