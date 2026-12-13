import CoreGraphics
import Testing
@testable import IslandCore

@Suite("Island swipe")
struct IslandSwipeTests {

    @Test("Fingers up dismisses with natural scrolling")
    func fingersUpDismissesWithNaturalScrolling() {
        // Natural scrolling on: AppKit inverts, so fingers up arrive negative.
        let delta = IslandSwipe.fingerDelta(-60, inverted: true)
        #expect(delta == 60)
        #expect(IslandSwipe.action(accumulated: delta) == .dismiss)
    }

    @Test("Fingers up dismisses without natural scrolling")
    func fingersUpDismissesWithoutNaturalScrolling() {
        let delta = IslandSwipe.fingerDelta(60, inverted: false)
        #expect(delta == 60)
        #expect(IslandSwipe.action(accumulated: delta) == .dismiss)
    }

    @Test("Fingers down expands with natural scrolling")
    func fingersDownExpandsWithNaturalScrolling() {
        let delta = IslandSwipe.fingerDelta(60, inverted: true)
        #expect(delta == -60)
        #expect(IslandSwipe.action(accumulated: delta) == .expand)
    }

    @Test("Fingers down expands without natural scrolling")
    func fingersDownExpandsWithoutNaturalScrolling() {
        let delta = IslandSwipe.fingerDelta(-60, inverted: false)
        #expect(delta == -60)
        #expect(IslandSwipe.action(accumulated: delta) == .expand)
    }

    @Test("Short travel does nothing")
    func shortTravelDoesNothing() {
        #expect(IslandSwipe.action(accumulated: 12) == nil)
        #expect(IslandSwipe.action(accumulated: -39) == nil)
        #expect(IslandSwipe.action(accumulated: 0) == nil)
    }

    @Test("The threshold is inclusive")
    func thresholdIsInclusive() {
        #expect(IslandSwipe.action(accumulated: IslandSwipe.threshold) == .dismiss)
        #expect(IslandSwipe.action(accumulated: -IslandSwipe.threshold) == .expand)
    }

    @Test("A trackpad scroll keeps its own size")
    func preciseTravelIsUnscaled() {
        #expect(IslandSwipe.wheelTravel(-60, inverted: true, precise: true) == 60)
        #expect(IslandSwipe.wheelTravel(60, inverted: true, precise: true) == -60)
    }

    @Test("Two wheel notches down open the list")
    func wheelNotchesReachThreshold() {
        // A notch is about three points on a mouse wheel, reported as coarse deltas.
        let one = IslandSwipe.wheelTravel(-3, inverted: false, precise: false)
        #expect(one == -30)
        #expect(IslandSwipe.action(accumulated: one) == nil)
        #expect(IslandSwipe.action(accumulated: one * 2) == .expand)
    }

    @Test("A wheel turned the other way reads as up")
    func wheelUpReadsAsUp() {
        let up = IslandSwipe.wheelTravel(3, inverted: false, precise: false)
        #expect(up == 30)
        #expect(IslandSwipe.action(accumulated: up * 2) == .dismiss)
    }

    @Test("Ordinary trackpad events add up to a gesture")
    func smallEventSumReachesThreshold() {
        let total = [14.0, 15.0, 13.0].reduce(CGFloat.zero) {
            $0 + IslandSwipe.fingerDelta($1, inverted: false)
        }
        #expect(IslandSwipe.action(accumulated: total) == .dismiss)
    }

    @Test("A press released lower than it started is a swipe down")
    func pressReleasedLowerIsASwipe() {
        #expect(IslandSwipe.isDownSwipe(from: CGPoint(x: 100, y: 900), to: CGPoint(x: 104, y: 880)))
        #expect(IslandSwipe.isDownSwipe(from: CGPoint(x: 100, y: 900), to: CGPoint(x: 100, y: 900 - IslandSwipe.swipeDistance)),
                "the distance is inclusive")
    }

    @Test("Short, upward or sideways travel is not a swipe down")
    func otherTravelIsNotASwipe() {
        #expect(!IslandSwipe.isDownSwipe(from: CGPoint(x: 100, y: 900), to: CGPoint(x: 100, y: 890)), "too short")
        #expect(!IslandSwipe.isDownSwipe(from: CGPoint(x: 100, y: 900), to: CGPoint(x: 100, y: 940)), "upwards")
        #expect(!IslandSwipe.isDownSwipe(from: CGPoint(x: 100, y: 900), to: CGPoint(x: 140, y: 870)), "more sideways than down")
    }
}
