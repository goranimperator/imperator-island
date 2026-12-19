import IslandCore
import Observation
import SwiftUI

/// One row's swipe, as its view reads it. A class of its own, so that dragging one row
/// redraws that row and no other. The rules are `RowSwipe`, which is tested; this only
/// carries its answers to the screen.
@Observable
@MainActor
final class RowSwipeState {
    /// How far the row has given way. The row is this much narrower and the Clear pill this
    /// wide, less the gap.
    private(set) var reveal: CGFloat = 0
    private(set) var isDragging = false
    private(set) var isOpen = false
    /// The row is on its way out: its Clear pill has taken the whole width.
    private(set) var isClearing = false

    @ObservationIgnored private var swipe = RowSwipe()
    @ObservationIgnored private var lastEndedAt = Date.distantPast

    /// A click that ends a drag must not open the app behind the row.
    var justSwiped: Bool { Date.now.timeIntervalSince(lastEndedAt) < 0.25 }

    func begin() {
        guard !isClearing else { return }
        swipe.begin()
        sync()
    }

    func drag(by dx: CGFloat, at time: TimeInterval, rowWidth: CGFloat) {
        guard !isClearing else { return }
        swipe.drag(by: dx, at: time, rowWidth: rowWidth)
        sync()
    }

    func end(rowWidth: CGFloat) -> RowSwipe.Release {
        guard !isClearing else { return .clear }
        let release = swipe.end(rowWidth: rowWidth)
        lastEndedAt = .now
        if release == .clear { isClearing = true }
        sync()
        return release
    }

    func close() {
        swipe.close()
        sync()
    }

    private func sync() {
        reveal = swipe.reveal
        isDragging = swipe.isDragging
        isOpen = swipe.isOpen
    }
}
