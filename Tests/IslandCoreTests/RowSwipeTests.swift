import CoreGraphics
import Foundation
import Testing

@testable import IslandCore

@Suite("Row swipe")
struct RowSwipeTests {
    private let width: CGFloat = 332
    private let open = IslandLayout.rowSwipeReveal

    private func drag(_ swipe: inout RowSwipe, _ total: CGFloat, steps: Int = 10, duration: TimeInterval = 0.5, from start: TimeInterval = 0) {
        for step in 1...steps {
            swipe.drag(by: total / CGFloat(steps), at: start + duration * Double(step) / Double(steps), rowWidth: width)
        }
    }

    @Test("The row follows the finger one to one up to the open width")
    func followsFinger() {
        var swipe = RowSwipe()
        swipe.begin()
        swipe.drag(by: 30, at: 0.01, rowWidth: width)
        #expect(swipe.reveal == 30)
        swipe.drag(by: 40, at: 0.02, rowWidth: width)
        #expect(swipe.reveal == 70)
    }

    @Test("Past the open width the row still follows the finger, up to its own width")
    func followsPastOpen() {
        var swipe = RowSwipe()
        swipe.begin()
        swipe.drag(by: open + 100, at: 0.01, rowWidth: width)
        #expect(swipe.reveal == open + 100)
        swipe.drag(by: 5000, at: 0.02, rowWidth: width)
        #expect(swipe.reveal == width)
    }

    @Test("Pulled past its own width, the row turns back with the finger at once")
    func turnsBackAtOnce() {
        var swipe = RowSwipe()
        swipe.begin()
        swipe.drag(by: width + 300, at: 0.01, rowWidth: width)
        swipe.drag(by: -100, at: 0.02, rowWidth: width)
        #expect(swipe.reveal == width - 100)
    }

    @Test("Cleared without a gesture, the pill takes the whole row")
    func clearWithoutGesture() {
        var swipe = RowSwipe()
        swipe.clear(rowWidth: width)
        #expect(swipe.reveal == width)
        #expect(!swipe.isOpen && !swipe.isDragging)
    }

    @Test("A slow drag to 60 % of the row, held and let go, clears it")
    func sixtyPercentClears() {
        var swipe = RowSwipe()
        swipe.begin()
        swipe.drag(by: width * 0.6, at: 0.5, rowWidth: width)
        swipe.drag(by: 0, at: 1.5, rowWidth: width)
        #expect(swipe.end(rowWidth: width) == .clear)
        #expect(swipe.reveal == width)
    }

    @Test("A fast drag held just short of 60 % and let go opens, it does not coast on")
    func heldShortOpens() {
        var swipe = RowSwipe()
        swipe.begin()
        drag(&swipe, width * 0.55, duration: 0.15)
        swipe.drag(by: 0, at: 1.5, rowWidth: width)
        #expect(swipe.end(rowWidth: width) == .snapOpen)
    }

    @Test("A fast swipe let go short of 60 % clears: its coast would carry it past")
    func fastSwipeCoastsPast() {
        var swipe = RowSwipe()
        swipe.begin()
        drag(&swipe, width * 0.4, duration: 0.15)
        #expect(swipe.reveal == width * 0.4)
        #expect(swipe.end(rowWidth: width) == .clear)
    }

    @Test("The row never moves right of where it started")
    func clampsAtClosed() {
        var swipe = RowSwipe()
        swipe.begin()
        swipe.drag(by: -50, at: 0.01, rowWidth: width)
        #expect(swipe.reveal == 0)
    }

    @Test("A short slow swipe lets go closed")
    func shortSwipeCloses() {
        var swipe = RowSwipe()
        swipe.begin()
        drag(&swipe, open * 0.3, duration: 1)
        #expect(swipe.end(rowWidth: width) == .snapClosed)
        #expect(swipe.reveal == 0)
        #expect(!swipe.isOpen)
    }

    @Test("Half way to open or more lets go open, with Clear to the right")
    func halfWayOpens() {
        var swipe = RowSwipe()
        swipe.begin()
        drag(&swipe, open * 0.6, duration: 1)
        #expect(swipe.end(rowWidth: width) == .snapOpen)
        #expect(swipe.reveal == open)
        #expect(swipe.isOpen)
    }

    @Test("A pull across most of the row clears it")
    func fullSwipeClears() {
        var swipe = RowSwipe()
        swipe.begin()
        drag(&swipe, width * 0.7, duration: 1)
        #expect(swipe.end(rowWidth: width) == .clear)
        #expect(swipe.reveal == width)
    }

    @Test("A hard flick clears the row once its pill is out")
    func flickClears() {
        var swipe = RowSwipe()
        swipe.begin()
        drag(&swipe, open * 1.2, duration: 0.06)
        #expect(swipe.end(rowWidth: width) == .clear)
    }

    @Test("A flick that never got past the open width does not clear")
    func shortFlickOpens() {
        var swipe = RowSwipe()
        swipe.begin()
        drag(&swipe, open * 0.5, duration: 0.03)
        #expect(swipe.end(rowWidth: width) == .snapOpen)
    }

    @Test("A swipe right on an open row closes it")
    func swipeRightCloses() {
        var swipe = RowSwipe()
        swipe.begin()
        drag(&swipe, open, duration: 1)
        _ = swipe.end(rowWidth: width)
        swipe.begin()
        #expect(swipe.reveal == open)
        drag(&swipe, -open * 0.7, duration: 1)
        #expect(swipe.end(rowWidth: width) == .snapClosed)
        #expect(swipe.reveal == 0)
    }

    @Test("A quick swipe right closes an open row even after a short travel")
    func quickRightCloses() {
        var swipe = RowSwipe()
        swipe.begin()
        drag(&swipe, open, duration: 1)
        _ = swipe.end(rowWidth: width)
        swipe.begin()
        drag(&swipe, -open * 0.3, duration: 0.05, from: 2)
        #expect(swipe.end(rowWidth: width) == .snapClosed)
    }

    @Test("Closing without a gesture sets the rest state")
    func programmatic() {
        var swipe = RowSwipe()
        swipe.begin()
        drag(&swipe, open, duration: 1)
        _ = swipe.end(rowWidth: width)
        #expect(swipe.isOpen && swipe.reveal == open)
        swipe.close()
        #expect(!swipe.isOpen && swipe.reveal == 0)
    }

    @Test("A release with no drag keeps the rest state")
    func releaseWithoutDrag() {
        var swipe = RowSwipe()
        #expect(swipe.end(rowWidth: width) == .snapClosed)
        swipe.begin()
        drag(&swipe, open, duration: 1)
        _ = swipe.end(rowWidth: width)
        #expect(swipe.end(rowWidth: width) == .snapOpen)
    }
}

@Suite("Swipe axis lock")
struct SwipeAxisTests {
    @Test("Nothing is decided before the first few points of travel")
    func undecidedEarly() {
        var lock = SwipeAxisLock()
        #expect(lock.feed(dx: 1, dy: 0) == nil)
        #expect(lock.axis == nil)
    }

    @Test("A sideways start locks horizontal for the rest of the gesture")
    func sidewaysLocks() {
        var lock = SwipeAxisLock()
        #expect(lock.feed(dx: 6, dy: 1) == .horizontal)
        #expect(lock.feed(dx: 0, dy: 40) == .horizontal)
    }

    @Test("An up or down start locks vertical, however far it wanders")
    func verticalLocks() {
        var lock = SwipeAxisLock()
        #expect(lock.feed(dx: 1, dy: 6) == .vertical)
        #expect(lock.feed(dx: 60, dy: 0) == .vertical)
    }

    @Test("A diagonal stroke goes to the list")
    func diagonalIsVertical() {
        var lock = SwipeAxisLock()
        #expect(lock.feed(dx: 5, dy: 4) == .vertical)
    }

    @Test("A reset starts a new gesture")
    func resets() {
        var lock = SwipeAxisLock()
        lock.feed(dx: 9, dy: 0)
        lock.reset()
        #expect(lock.axis == nil)
        #expect(lock.feed(dx: 0, dy: 9) == .vertical)
    }
}
