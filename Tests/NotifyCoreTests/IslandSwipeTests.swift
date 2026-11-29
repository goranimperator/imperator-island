import XCTest
@testable import NotifyCore

final class IslandSwipeTests: XCTestCase {
    func testFingersUpDismissesWithNaturalScrolling() {
        // Natural scrolling on: AppKit inverts, so fingers up arrive negative.
        let delta = IslandSwipe.fingerDelta(-60, inverted: true)
        XCTAssertEqual(delta, 60)
        XCTAssertEqual(IslandSwipe.action(accumulated: delta), .dismiss)
    }

    func testFingersUpDismissesWithoutNaturalScrolling() {
        let delta = IslandSwipe.fingerDelta(60, inverted: false)
        XCTAssertEqual(delta, 60)
        XCTAssertEqual(IslandSwipe.action(accumulated: delta), .dismiss)
    }

    func testFingersDownExpandsWithNaturalScrolling() {
        let delta = IslandSwipe.fingerDelta(60, inverted: true)
        XCTAssertEqual(delta, -60)
        XCTAssertEqual(IslandSwipe.action(accumulated: delta), .expand)
    }

    func testFingersDownExpandsWithoutNaturalScrolling() {
        let delta = IslandSwipe.fingerDelta(-60, inverted: false)
        XCTAssertEqual(delta, -60)
        XCTAssertEqual(IslandSwipe.action(accumulated: delta), .expand)
    }

    func testShortTravelDoesNothing() {
        XCTAssertNil(IslandSwipe.action(accumulated: 12))
        XCTAssertNil(IslandSwipe.action(accumulated: -39))
        XCTAssertNil(IslandSwipe.action(accumulated: 0))
    }

    func testThresholdIsInclusive() {
        XCTAssertEqual(IslandSwipe.action(accumulated: IslandSwipe.threshold), .dismiss)
        XCTAssertEqual(IslandSwipe.action(accumulated: -IslandSwipe.threshold), .expand)
    }

    func testSmallEventSumReachesThreshold() {
        // Three ordinary trackpad events add up to a gesture.
        let total = [14.0, 15.0, 13.0].reduce(CGFloat.zero) { $0 + IslandSwipe.fingerDelta($1, inverted: false) }
        XCTAssertEqual(IslandSwipe.action(accumulated: total), .dismiss)
    }
}
