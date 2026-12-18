import Testing

@testable import IslandCore

@Suite("Vanished guard")
struct VanishedGuardTests {
    @Test("One row cleared out of several applies at once")
    func partialLossApplies() {
        var guardrail = VanishedGuard()
        let verdict = guardrail.judge(vanished: [3], trackedCount: 4)
        #expect(verdict.apply == [3])
        #expect(!verdict.recheck)
    }

    @Test("Losing every row waits for a second look")
    func totalLossWaits() {
        var guardrail = VanishedGuard()
        let first = guardrail.judge(vanished: [1, 2, 3], trackedCount: 3)
        #expect(first.apply.isEmpty)
        #expect(first.recheck)
    }

    @Test("The same total loss twice in a row applies")
    func totalLossConfirmed() {
        var guardrail = VanishedGuard()
        _ = guardrail.judge(vanished: [1, 2], trackedCount: 2)
        let second = guardrail.judge(vanished: [1, 2], trackedCount: 2)
        #expect(second.apply == [1, 2])
        #expect(!second.recheck)
    }

    @Test("A daemon that wrote its history back cancels the wait")
    func restartRecovers() {
        var guardrail = VanishedGuard()
        _ = guardrail.judge(vanished: [1, 2], trackedCount: 2)
        let back = guardrail.judge(vanished: [], trackedCount: 2)
        #expect(back.apply.isEmpty)
        let again = guardrail.judge(vanished: [1, 2], trackedCount: 2)
        #expect(again.apply.isEmpty)
        #expect(again.recheck)
    }
}

@Suite("Page backlog")
struct PageBacklogTests {
    @Test("A full page means more rows are waiting")
    func fullPage() {
        #expect(PageBacklog.hasMore(rawRecords: PageBacklog.limit))
        #expect(PageBacklog.hasMore(rawRecords: 5, limit: 5))
    }

    @Test("A short page means the backlog is read")
    func shortPage() {
        #expect(!PageBacklog.hasMore(rawRecords: PageBacklog.limit - 1))
        #expect(!PageBacklog.hasMore(rawRecords: 0))
    }
}

@Suite("Watcher policy")
struct WatcherPolicyTests {
    @Test("A healthy store ticks slowly")
    func healthyTick() {
        #expect(WatcherPolicy.tickSeconds(hasStore: true, seesEveryWrite: true, accessProblem: false) == 10)
    }

    @Test("Missing access backs off, a search without a problem stays fast")
    func searchTick() {
        #expect(WatcherPolicy.tickSeconds(hasStore: false, seesEveryWrite: false, accessProblem: true) == 30)
        #expect(WatcherPolicy.tickSeconds(hasStore: false, seesEveryWrite: false, accessProblem: false) == 2)
    }

    @Test("The health check is skipped while access is missing")
    func healthSkipped() {
        #expect(!WatcherPolicy.shouldCheckHealth(accessProblem: true))
        #expect(WatcherPolicy.shouldCheckHealth(accessProblem: false))
    }
}
