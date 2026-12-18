import Testing
@testable import IslandCore

@Suite("Island background")
struct IslandBackgroundTests {
    @Test("Glass is the default and the three choices keep their stored names")
    func choices() {
        #expect(IslandBackground.default == .glass)
        #expect(IslandBackground.allCases.map(\.rawValue) == ["glass", "darkGlass", "frost", "darkFrost"])
        #expect(IslandBackground.allCases.map(\.title) == ["Glass", "Dark glass", "Frost", "Dark frost"])
    }

    @Test("An unknown stored value means the default")
    func unknownMeansDefault() {
        #expect(IslandBackground.resolve("darkFrost") == .darkFrost)
        #expect(IslandBackground.resolve("darkGlass") == .darkGlass)
        #expect(IslandBackground.resolve("") == .glass)
        #expect(IslandBackground.resolve("tinted") == .glass)
    }

    @Test("Only Dark frost has a dark fill")
    func fill() {
        #expect(IslandBackground.glass.fillOpacity == 0)
        #expect(IslandBackground.frost.fillOpacity == 0)
        #expect(IslandBackground.darkFrost.fillOpacity == 0.5)
        #expect(IslandBackground.darkGlass.fillOpacity == 0.25)
        #expect(IslandBackground.allCases.filter(\.isClear) == [.glass, .darkGlass])
    }

    @Test("The glass tint follows the system slider from 0.15 to 0.6")
    func tint() {
        #expect(IslandBackground.glassTint(systemAmount: 0) == 0.15)
        #expect(abs(IslandBackground.glassTint(systemAmount: 1) - 0.6) < 0.0001)
        #expect(IslandBackground.glassTint(systemAmount: -3) == 0.15)
        #expect(abs(IslandBackground.glassTint(systemAmount: 9) - 0.6) < 0.0001)
    }
}
