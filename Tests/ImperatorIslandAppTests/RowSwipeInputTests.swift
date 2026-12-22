import AppKit
import IslandCore
import Testing

@testable import ImperatorIslandApp

/// An open list of `count` rows that stands where the app draws it before any scroll.
func openList(_ count: Int) -> IslandModel {
    let model = IslandModel()
    for id in 1...count {
        model.present(
            IslandNotification(
                id: Int64(id), bundleIdentifier: "com.apple.mail", title: "Title \(id)", subtitle: "", body: "Body",
                deliveredAt: Date(timeIntervalSinceReferenceDate: Double(id))
            ),
            appName: "Mail"
        )
    }
    model.showList()
    model.rowsFrame = CGRect(
        x: IslandLayout.listPadding, y: IslandMetrics.topMargin,
        width: IslandLayout.bannerWidth, height: CGFloat(count) * IslandLayout.rowPitch - IslandLayout.rowSpacing
    )
    return model
}

/// The middle of the place where a row stands before any scroll, counted from the top.
private func place(_ index: Int) -> CGPoint {
    CGPoint(
        x: IslandLayout.listPadding + IslandLayout.bannerWidth / 2,
        y: IslandMetrics.topMargin + CGFloat(index) * IslandLayout.rowPitch + IslandLayout.queueRowHeight / 2
    )
}

@Suite("Row swipe input")
struct RowSwipeInputTests {
    private let view = NSView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
    private let input = RowSwipeInput()

    /// `CGScrollPhase` as the event field holds it. Zero is a wheel that reports no phase.
    private enum Phase: Int64 {
        case none = 0
        case began = 1
        case changed = 2
        case ended = 4
    }

    private func scroll(dx: Int32, dy: Int32, _ phase: Phase) throws -> NSEvent {
        let event = try #require(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0
        ))
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase.rawValue)
        // Else the event stands where the mouse happens to be.
        event.location = .zero
        return try #require(NSEvent(cgEvent: event))
    }

    /// A list whose first row is where the events are.
    private func listUnderPointer() throws -> IslandModel {
        let model = openList(2)
        let pointer = RowSwipeInput.point(of: try scroll(dx: 0, dy: 0, .none), in: view)
        model.rowsFrame.origin = CGPoint(x: pointer.x - 10, y: pointer.y - 10)
        return model
    }

    @Test("A wheel that reports no phase scrolls the list and never locks it")
    func phaselessWheel() throws {
        let model = try listUnderPointer()
        let sideways = input.handle(try scroll(dx: -20, dy: 0, .none), model: model, in: view)
        let down = input.handle(try scroll(dx: 0, dy: -20, .none), model: model, in: view)
        #expect(!sideways && !down, "taken from the list, it would never be let go: no phase says the gesture ended")
    }

    @Test("A sideways swipe with phases is taken, and the next vertical one is not")
    func swipeWithPhases() throws {
        let model = try listUnderPointer()
        _ = input.handle(try scroll(dx: -20, dy: 0, .began), model: model, in: view)
        let moved = input.handle(try scroll(dx: -20, dy: 0, .changed), model: model, in: view)
        let ended = input.handle(try scroll(dx: 0, dy: 0, .ended), model: model, in: view)
        #expect(moved && ended)
        let next = input.handle(try scroll(dx: 0, dy: -20, .began), model: model, in: view)
        #expect(!next)
    }
}

@Suite("Row swipes in the open list")
struct ListSwipeTests {
    @Test("A row on its way out stays out when another row is swiped")
    func clearingRowStaysOut() {
        let model = openList(2)
        let first = model.rows[0].id
        model.swipeBegan(first)
        model.swipeMoved(first, by: IslandLayout.bannerWidth, at: 1)
        model.swipeEnded(first)
        model.swipeBegan(model.rows[1].id)
        #expect(model.swipeState(for: first).reveal == IslandLayout.bannerWidth)
    }

    @Test("A swipe never lands on a row that has left the list")
    func removedRowIsNotHit() {
        let model = openList(2)
        let next = model.rows[1].id
        model.clearRow(model.rows[0])
        #expect(model.rowID(at: place(0)) == next, "the next row takes the place")
        #expect(model.rowID(at: place(1)) == nil)
    }

    @Test("A swipe finds the row that has scrolled to the pointer, and none between two rows")
    func rowUnderPointer() {
        let model = openList(20)
        #expect(model.rowID(at: place(2)) == model.rows[2].id)
        model.rowsFrame.origin.y -= 5 * IslandLayout.rowPitch
        #expect(model.rowID(at: place(2)) == model.rows[7].id)
        let gap = CGPoint(x: place(2).x, y: place(2).y + IslandLayout.rowPitch / 2)
        #expect(model.rowID(at: gap) == nil)
        #expect(model.rowID(at: CGPoint(x: 2, y: place(2).y)) == nil, "beside the rows")
    }

    @Test("A swipe on Clear all moves no row, not even the one hidden under the button")
    func buttonIsNoRow() {
        let model = openList(20)
        let buttonTop = model.clearAllTop
        #expect(model.listLayout.scrolls)
        #expect(model.rowID(at: CGPoint(x: place(0).x, y: buttonTop - IslandLayout.clearAllGap - 10)) != nil)
        for y in stride(from: buttonTop + 1, to: buttonTop + IslandLayout.clearAllBand, by: 4) {
            #expect(model.rowID(at: CGPoint(x: place(0).x, y: y)) == nil)
        }
    }

    @Test("A row gets its Clear pill with the first swipe and keeps it while it closes")
    func pillComesWithTheSwipe() {
        let model = openList(2)
        let row = model.rows[0].id
        let state = model.swipeState(for: row)
        #expect(!state.needsPill, "a row nobody swiped pays for no second piece of glass")
        model.swipeBegan(row)
        #expect(state.needsPill)
        model.swipeMoved(row, by: 20, at: 1)
        model.swipeEnded(row)
        #expect(state.reveal == 0)
        #expect(state.needsPill, "on screen the pill is still getting narrower")
    }

    @Test("Clear without a swipe brings the pill too")
    func pillComesWithClear() {
        let model = openList(1)
        let row = model.rows[0].id
        model.swipeAway(row)
        #expect(model.swipeState(for: row).needsPill)
    }

    @Test("Clear takes the whole row at once, closes the other open one and drops the row")
    func clearWithoutSwipe() async {
        let model = openList(3)
        let ids = model.rows.map(\.id)
        model.swipeBegan(ids[1])
        model.swipeMoved(ids[1], by: IslandLayout.rowSwipeReveal, at: 1)
        model.swipeEnded(ids[1])
        #expect(model.swipeState(for: ids[1]).isOpen)

        model.swipeAway(ids[0])
        #expect(model.swipeState(for: ids[0]).isClearing)
        #expect(model.swipeState(for: ids[0]).reveal == IslandLayout.bannerWidth)
        #expect(!model.swipeState(for: ids[1]).isOpen)

        for _ in 0..<200 where model.rows.count == 3 { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(model.rows.map(\.id) == [ids[1], ids[2]])
    }
}
