import CoreGraphics
import Testing
@testable import IslandCore

/// The island and the menu bar read swipes through one accumulator. These pin what each
/// of them used to do on its own, so merging the two changed neither.
@Suite("Scroll gesture")
struct ScrollGestureTests {
    @Test("Travel adds up and fires once at the threshold")
    func travelAddsUpAndFiresOnce() {
        var gesture = ScrollGesture()
        #expect(gesture.feed(delta: -15, at: 0.00) == nil)
        #expect(gesture.feed(delta: -15, at: 0.02) == nil)
        #expect(gesture.feed(delta: -15, at: 0.04) == .expand)
        #expect(gesture.feed(delta: -60, at: 0.06) == nil, "the rest of the gesture is spent")
    }

    @Test("Fingers up dismisses")
    func fingersUpDismisses() {
        var gesture = ScrollGesture()
        #expect(gesture.feed(delta: 50, at: 0) == .dismiss)
    }

    @Test("Inertia never counts")
    func momentumNeverCounts() {
        var gesture = ScrollGesture()
        #expect(gesture.feed(delta: -30, at: 0.00) == nil)
        #expect(gesture.feed(delta: -100, at: 0.02, momentum: true) == nil)
        #expect(gesture.feed(delta: -5, at: 0.04) == nil, "only the fingers' 35 points count")
        #expect(gesture.feed(delta: -5, at: 0.06) == .expand)
    }

    @Test("Inertia does not keep a spent gesture alive")
    func momentumDoesNotExtendTheGesture() {
        var gesture = ScrollGesture()
        #expect(gesture.feed(delta: -50, at: 0.0) == .expand)
        for step in 1...20 {
            #expect(gesture.feed(delta: -50, at: 0.0 + Double(step) * 0.05, momentum: true) == nil)
        }
        // The fingers stopped 1 s ago, the coast in between does not count as gesture.
        #expect(gesture.feed(delta: -50, at: 1.0) == .expand, "a new swipe after a real pause fires")
    }

    @Test("A new trackpad gesture starts afresh inside the pause")
    func beganStartsAfresh() {
        var gesture = ScrollGesture()
        #expect(gesture.feed(delta: -50, at: 0.00) == .expand)
        #expect(gesture.feed(delta: -50, at: 0.10) == nil, "same gesture, already fired")
        #expect(gesture.feed(delta: -50, at: 0.20, began: true) == .expand)
    }

    @Test("A pause drops the travel of an unfinished gesture")
    func pauseDropsTravel() {
        var gesture = ScrollGesture()
        #expect(gesture.feed(delta: -30, at: 0.0) == nil)
        #expect(gesture.feed(delta: -30, at: 0.0 + ScrollGesture.gap + 0.01) == nil, "30 and 30 are two gestures")
    }

    @Test("Leaving the area drops the travel but keeps a fired gesture fired")
    func dropTravelKeepsConsumed() {
        var gesture = ScrollGesture()
        #expect(gesture.feed(delta: -30, at: 0.00) == nil)
        gesture.dropTravel()
        #expect(gesture.feed(delta: -30, at: 0.02) == nil, "the travel before leaving is gone")
        #expect(gesture.feed(delta: -20, at: 0.04) == .expand)
        gesture.dropTravel()
        #expect(gesture.feed(delta: -50, at: 0.06) == nil, "still the gesture that fired")
    }

    @Test("Two wheel notches make a gesture")
    func wheelNotches() {
        var gesture = ScrollGesture()
        let notch = IslandSwipe.wheelTravel(-3, inverted: false, precise: false)
        #expect(gesture.feed(delta: notch, at: 0.0) == nil)
        #expect(gesture.feed(delta: notch, at: 0.1) == .expand)
    }
}
