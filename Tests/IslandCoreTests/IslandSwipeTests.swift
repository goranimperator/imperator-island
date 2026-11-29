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

    @Test("Ordinary trackpad events add up to a gesture")
    func smallEventSumReachesThreshold() {
        let total = [14.0, 15.0, 13.0].reduce(CGFloat.zero) {
            $0 + IslandSwipe.fingerDelta($1, inverted: false)
        }
        #expect(IslandSwipe.action(accumulated: total) == .dismiss)
    }
}
