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
    /// The Clear pill is glass of its own, so a row gets it with its first swipe. It stays
    /// from then on, because it is still getting narrower when the row has closed.
    private(set) var needsPill = false

    @ObservationIgnored private var swipe = RowSwipe()

    func begin() {
        guard !isClearing else { return }
        swipe.begin()
        needsPill = true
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
        if release == .clear { isClearing = true }
        sync()
        return release
    }

    func clear(rowWidth: CGFloat) {
        swipe.clear(rowWidth: rowWidth)
        isClearing = true
        needsPill = true
        sync()
    }

    func close() {
        guard !isClearing else { return }
        swipe.close()
        sync()
    }

    private func sync() {
        reveal = swipe.reveal
        isDragging = swipe.isDragging
        isOpen = swipe.isOpen
    }
}
