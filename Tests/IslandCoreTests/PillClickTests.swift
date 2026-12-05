import Testing
@testable import IslandCore

@Suite("Pill clicks")
struct PillClickTests {

    @Test("A single click waits one double click interval, capped")
    func singleClickWaits() {
        var state = PillClickState()
        let decision = state.click(count: 1, doubleClickInterval: 0.5)
        #expect(decision == .waitForSecondClick(seconds: 0.35))
        #expect(state.isWaiting)
    }

    @Test("A short system interval is used as it is")
    func shortIntervalIsUsed() {
        var state = PillClickState()
        let decision = state.click(count: 1, doubleClickInterval: 0.2)
        #expect(decision == .waitForSecondClick(seconds: 0.2))
    }

    @Test("A double click opens the list, not the app")
    func doubleClickOpensList() {
        var state = PillClickState()
        let first = state.click(count: 1, doubleClickInterval: 0.3)
        #expect(first == .waitForSecondClick(seconds: 0.3))
        let second = state.click(count: 2, doubleClickInterval: 0.3)
        #expect(second == .showList)
        #expect(!state.isWaiting)
        // The wait that the first click started must not open anything afterwards.
        let afterWait = state.waitElapsed()
        #expect(afterWait == .ignore)
    }

    @Test("A double click with no waiting first click still opens the list")
    func doubleClickAloneOpensList() {
        var state = PillClickState()
        let decision = state.click(count: 2, doubleClickInterval: 0.3)
        #expect(decision == .showList)
    }

    @Test("The wait elapsing opens the app once")
    func waitElapsingOpensOnce() {
        var state = PillClickState()
        let first = state.click(count: 1, doubleClickInterval: 0.3)
        #expect(first != .ignore)
        let waited = state.waitElapsed()
        #expect(waited == .openApp)
        let again = state.waitElapsed()
        #expect(again == .ignore)
    }

    @Test("A cancelled wait never opens the app")
    func cancelledWaitNeverOpens() {
        var state = PillClickState()
        let first = state.click(count: 1, doubleClickInterval: 0.3)
        #expect(first != .ignore)
        let cancelled = state.cancelWait()
        #expect(cancelled)
        let waited = state.waitElapsed()
        #expect(waited == .ignore)
        let secondCancel = state.cancelWait()
        #expect(!secondCancel)
    }

    @Test("A second single click while waiting is ignored")
    func secondSingleClickIsIgnored() {
        var state = PillClickState()
        let first = state.click(count: 1, doubleClickInterval: 0.3)
        #expect(first != .ignore)
        let second = state.click(count: 1, doubleClickInterval: 0.3)
        #expect(second == .ignore)
        let waited = state.waitElapsed()
        #expect(waited == .openApp)
    }

    @Test("A click count that is not a click is ignored")
    func nonsenseClickCountIsIgnored() {
        var state = PillClickState()
        let zero = state.click(count: 0, doubleClickInterval: 0.3)
        let negative = state.click(count: -1, doubleClickInterval: 0.3)
        #expect(zero == .ignore)
        #expect(negative == .ignore)
        #expect(!state.isWaiting)
    }
}
