import Testing
@testable import IslandCore

@Suite("Queue trimming")
struct QueueTrimTests {

    @Test("The cap is twenty")
    func capIsTwenty() {
        #expect(QueueLimits.maxRows == 20)
    }

    @Test("An overflow keeps the newest twenty and drops the oldest")
    func overflowKeepsNewest() {
        let ids = (1...25).map(Int64.init)
        let kept = QueueTrim.keepNewest(ids)
        #expect(kept.count == 20)
        #expect(kept.first == 6)
        #expect(kept.last == 25)
    }

    @Test("The row that just arrived survives the trim")
    func newestRowSurvives() {
        let ids = (1...20).map(Int64.init)
        #expect(QueueTrim.keepNewest(ids) == ids)
        let overflowing = QueueTrim.keepNewest(ids + [21])
        #expect(overflowing.last == 21)
        #expect(overflowing.count == 20)
    }
}
