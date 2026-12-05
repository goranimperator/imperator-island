import Testing
@testable import IslandCore

@Suite("Island contrast")
struct IslandContrastTests {

    @Test("White on white is 1:1 and white on black is 21:1")
    func theEnds() {
        #expect(abs(IslandContrast.ratio(background: 1.0) - 1.0) < 0.001)
        #expect(abs(IslandContrast.ratio(background: 0.0) - 21.0) < 0.001)
    }

    @Test("The dark bed carries the contrast the tint cannot")
    func theBedCarriesContrast() {
        #expect(!IslandContrast.passesWithScrim(0.40))
        #expect(IslandContrast.passesWithScrim(IslandGlassTint.scrimOpacity))
        // The bed must not turn the glass into a black box: 0.75 measured 12.8:1 on a
        // white page, far past the rule.
        #expect(IslandContrast.measuredBackground(backdrop: 1, scrim: 0.75) < 0.05)
    }

    @Test("The measured fit reproduces both screenshots it was fitted to")
    func theFitMatchesTheScreenshots() {
        #expect(abs(IslandContrast.measuredBackground(backdrop: 1, scrim: 0) - 0.578) < 0.001)
        #expect(abs(IslandContrast.measuredBackground(backdrop: 1, scrim: 0.75) - 0.032) < 0.004)
    }

    @Test("A black backdrop needs nothing at all")
    func blackBackdropNeedsNothing() {
        #expect(IslandContrast.ratio(background: 0) >= 4.5)
        #expect(IslandContrast.measuredBackground(backdrop: 0, scrim: 0) == 0)
    }
}
