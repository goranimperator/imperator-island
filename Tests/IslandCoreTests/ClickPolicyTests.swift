import Testing
@testable import IslandCore

@Suite("Click policy")
struct ClickPolicyTests {

    @Test("The wait is capped at 0.35 s")
    func waitIsCapped() {
        #expect(ClickPolicy.singleClickWait(doubleClickInterval: 0.5) == 0.35)
    }

    @Test("A shorter system interval wins")
    func shorterIntervalWins() {
        #expect(ClickPolicy.singleClickWait(doubleClickInterval: 0.2) == 0.2)
    }

    @Test("A nonsense interval never waits")
    func negativeIntervalNeverWaits() {
        #expect(ClickPolicy.singleClickWait(doubleClickInterval: -1) == 0)
    }
}
