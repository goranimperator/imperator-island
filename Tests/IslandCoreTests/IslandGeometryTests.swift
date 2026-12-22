import CoreGraphics
import Testing
@testable import IslandCore

@Suite("Island geometry")
struct IslandGeometryTests {
    private let collapsed = CGSize(width: 200, height: 43)
    private let expanded = CGSize(width: 300, height: 400)

    @Test("The union is the wider and the taller of the two states")
    func unionTakesTheLarger() {
        let union = IslandGeometry.unionSize(collapsed: collapsed, expanded: expanded)
        #expect(union == CGSize(width: 300, height: 400))
    }

    @Test("A wide short state and a narrow tall state both fit")
    func unionFitsBoth() {
        let union = IslandGeometry.unionSize(
            collapsed: CGSize(width: 300, height: 43),
            expanded: CGSize(width: 280, height: 200)
        )
        #expect(union == CGSize(width: 300, height: 200))
    }

    @Test("A banner that is taller than the list still fits")
    func unionFitsTallBanner() {
        let union = IslandGeometry.unionSize(collapsed: collapsed, expanded: CGSize(width: 300, height: 40))
        #expect(union == CGSize(width: 300, height: 43))
    }

    @Test("The snap delay is 0.30 s")
    func snapDelayIsThreeHundredMilliseconds() {
        #expect(IslandGeometry.snapDelay == 0.30)
    }

    @Test("A panel smaller than its content does not hold it")
    func smallPanelDoesNotHold() {
        #expect(IslandGeometry.holds(content: CGSize(width: 300, height: 400), in: CGSize(width: 300, height: 399)) == false)
        #expect(IslandGeometry.holds(content: CGSize(width: 300, height: 400), in: CGSize(width: 300, height: 400)) == true)
        // Half a point of rounding is allowed.
        #expect(IslandGeometry.holds(content: CGSize(width: 300.4, height: 400.4), in: CGSize(width: 300, height: 400)) == true)
    }
}
