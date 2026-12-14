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
        #expect(IslandHitShape.contains(point: CGPoint(x: 100, y: -1), in: pill, expanded: false, margin: IslandHitShape.margin))
        #expect(!IslandHitShape.contains(point: CGPoint(x: 100, y: -12), in: pill, expanded: false, margin: IslandHitShape.margin))
    }

    @Test("The rounded corners of the list are outside the shape")
    func listCornersAreOutside() {
        let corner = CGPoint(x: 2, y: 2)
        #expect(!IslandHitShape.contains(point: corner, in: list, expanded: true, margin: 0))
        // A point on the diagonal, just inside the corner circle of the rows.
        #expect(IslandHitShape.contains(point: CGPoint(x: 26, y: 26), in: list, expanded: true, margin: 0))
    }

    @Test("The gutters and the air under the last row belong to the app behind")
    func listGuttersAreOutside() {
        // Unflipped, like the panel: y grows upwards, so the bottom padding is at small y.
        let middleY = list.midY
        #expect(!IslandHitShape.contains(point: CGPoint(x: 5, y: middleY), in: list, expanded: true, margin: 0))
        #expect(IslandHitShape.contains(point: CGPoint(x: IslandLayout.listPadding + 5, y: middleY), in: list, expanded: true, margin: 0))
        #expect(!IslandHitShape.contains(point: CGPoint(x: 150, y: 4), in: list, expanded: true, margin: 0))
        #expect(IslandHitShape.contains(point: CGPoint(x: 150, y: IslandLayout.listBottomPadding + 4), in: list, expanded: true, margin: 0))
        // A hosted view's y grows downwards, so the same padding is at large y.
        #expect(!IslandHitShape.contains(point: CGPoint(x: 150, y: list.maxY - 4), in: list, expanded: true, margin: 0, flipped: true))
        #expect(IslandHitShape.contains(point: CGPoint(x: 150, y: 20), in: list, expanded: true, margin: 0, flipped: true))
    }

    @Test("A margin that is passed in grows the corner with the frame")
    func marginGrowsTheCorner() {
        // Half a corner radius in from the corner of the inflated frame, on the diagonal.
        let margin: CGFloat = 8
        let inflatedCorner = CGPoint(x: -margin, y: -margin)
        #expect(!IslandHitShape.contains(point: inflatedCorner, in: pill, expanded: false, margin: margin))
        #expect(IslandHitShape.contains(point: CGPoint(x: IslandLayout.bannerCorner, y: IslandLayout.bannerCorner), in: pill, expanded: false, margin: margin))
    }

    @Test("The pill's rounded ends behave like circles")
    func pillEndsAreCircles() {
        let radius = pill.height / 2
        #expect(IslandHitShape.contains(point: CGPoint(x: radius, y: radius), in: pill, expanded: false, margin: 0))
        #expect(!IslandHitShape.contains(point: CGPoint(x: 1, y: 1), in: pill, expanded: false, margin: 0))
    }

    @Test("A frame with no size holds nothing")
    func emptyFrameHoldsNothing() {
        #expect(!IslandHitShape.contains(point: .zero, in: .zero, expanded: false, margin: 0))
    }
}
