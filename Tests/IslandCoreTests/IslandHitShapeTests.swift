import CoreGraphics
import Testing
@testable import IslandCore

@Suite("Island hit shape")
struct IslandHitShapeTests {
    private let pill = CGRect(x: 0, y: 0, width: 200, height: 43)
    private let list = CGRect(x: 0, y: 0, width: 300, height: 220)

    @Test("The middle of the pill is inside")
    func pillMiddleIsInside() {
        #expect(IslandHitShape.contains(point: CGPoint(x: 100, y: 21), in: pill, expanded: false, margin: 0))
    }

    @Test("With no margin, one point outside the pill is outside")
    func onePointOutsidePillIsOutside() {
        // The capsule's top edge at the middle of its width.
        #expect(!IslandHitShape.contains(point: CGPoint(x: 100, y: -1), in: pill, expanded: false, margin: 0))
        #expect(!IslandHitShape.contains(point: CGPoint(x: 100, y: 44), in: pill, expanded: false, margin: 0))
        #expect(!IslandHitShape.contains(point: CGPoint(x: -1, y: 21), in: pill, expanded: false, margin: 0))
    }

    @Test("With the hit margin, the same point counts as inside")
    func marginCountsAsInside() {
        #expect(IslandHitShape.contains(point: CGPoint(x: 100, y: -1), in: pill, expanded: true, margin: IslandHitShape.margin))
        #expect(!IslandHitShape.contains(point: CGPoint(x: 100, y: -12), in: pill, expanded: true, margin: IslandHitShape.margin))
    }

    @Test("The rounded corners of the list are outside the shape")
    func listCornersAreOutside() {
        let corner = CGPoint(x: 2, y: 2)
        #expect(!IslandHitShape.contains(point: corner, in: list, expanded: true, margin: 0))
        // A point on the diagonal, just inside the corner circle.
        #expect(IslandHitShape.contains(point: CGPoint(x: 26, y: 26), in: list, expanded: true, margin: 0))
    }

    @Test("The pill's rounded ends behave like circles")
    func pillEndsAreCircles() {
        let radius = pill.height / 2
        #expect(IslandHitShape.contains(point: CGPoint(x: radius, y: radius), in: pill, expanded: false, margin: 0))
        #expect(!IslandHitShape.contains(point: CGPoint(x: 1, y: 1), in: pill, expanded: false, margin: 0))
    }

    @Test("During the morph either shape counts")
    func morphUsesBothShapes() {
        let tall = CGRect(x: 0, y: 0, width: 300, height: 300)
        #expect(IslandHitShape.containsDuringMorph(point: CGPoint(x: 150, y: 150), in: tall, margin: 0))
    }

    @Test("A frame with no size holds nothing")
    func emptyFrameHoldsNothing() {
        #expect(!IslandHitShape.contains(point: .zero, in: .zero, expanded: false, margin: 0))
    }
}
