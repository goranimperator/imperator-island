import Foundation
import Testing
@testable import IslandCore

/// Shared fixture: an entry with a given record id, sender and delivery second.
private func entry(_ id: Int64, _ bundle: String = "com.apple.mail", at second: Double = 0) -> IslandQueue.Entry {
    IslandQueue.Entry(
        notification: IslandNotification(
            id: id,
            bundleIdentifier: bundle,
            title: "Title \(id)",
            subtitle: "",
            body: "Body \(id)",
            deliveredAt: Date(timeIntervalSinceReferenceDate: 800_000_000 + second)
        ),
        appName: "App"
    )
}

/// Shows two entries one after the other and lets both time out, so the history holds
/// `[second, first]` and nothing is live.
private func queueWithHistory(_ first: IslandQueue.Entry, _ second: IslandQueue.Entry) -> IslandQueue {
    var queue = IslandQueue()
    _ = queue.present(first)
    _ = queue.dismiss()
    _ = queue.present(second)
    _ = queue.dismiss()
    return queue
}

@Suite("Island queue history")
struct IslandQueueHistoryTests {
    @Test("The gesture with nothing live opens the history, oldest first")
    func gestureOpensHistory() {
        var queue = queueWithHistory(entry(1), entry(2))
        let change = queue.showList()
        #expect(change.contains(.showing))
        #expect(queue.isHistoryList)
        #expect(queue.phase == .expanded)
        #expect(queue.rows.map(\.id) == [1, 2])
        #expect(queue.pendingCount == 0, "history rows were seen, the badge stays dark")
    }

    @Test("Closing the history list replays nothing")
    func closingReplaysNothing() {
        var queue = queueWithHistory(entry(1), entry(2))
        _ = queue.showList()
        _ = queue.dismiss()
        #expect(queue.phase == .hidden)
        #expect(queue.current == nil)
        #expect(queue.queued.isEmpty)
        #expect(queue.presentNext().isEmpty, "the controller's close calls this, and nothing may come back")
        #expect(queue.current == nil)
        #expect(queue.history.map(\.id) == [2, 1], "the history stays for the next gesture")
    }

    @Test("A live arrival while the history list is open survives the close")
    func liveArrivalSurvivesClose() {
        var queue = queueWithHistory(entry(1), entry(2))
        _ = queue.showList()
        let change = queue.present(entry(3, at: 10))
        #expect(change == .queue)
        #expect(queue.rows.map(\.id) == [1, 2], "the list keeps drawing the history")
        #expect(queue.pendingCount == 1, "the badge counts the live arrival")
        #expect(queue.trackedRecordIDs.contains(3), "the held arrival is checked against the store")

        _ = queue.collapse()
        #expect(!queue.isHistoryList)
        #expect(queue.queued.map(\.id) == [3])
        _ = queue.presentNext()
        #expect(queue.current?.id == 3)
        #expect(queue.phase == .collapsed)
    }

    @Test("Opening the sender of the row the list opens on closes it without a replay")
    func openingSenderClosesHistoryList() {
        var queue = queueWithHistory(entry(1, "com.apple.mail"), entry(2, "com.apple.Safari"))
        _ = queue.showList()
        #expect(queue.current?.id == 1)
        _ = queue.remove { $0.notification.bundleIdentifier == "com.apple.mail" }
        #expect(!queue.isHistoryList)
        #expect(queue.phase == .hidden)
        #expect(queue.queued.isEmpty, "Safari's history row must not come back as a pill")
        #expect(queue.presentNext().isEmpty)
        #expect(queue.history.map(\.id) == [2], "Mail's row was seen, Safari's stays in the history")
    }

    @Test("A history row that leaves the store closes the list without a replay")
    func vanishedRowClosesHistoryList() {
        var queue = queueWithHistory(entry(1), entry(2))
        _ = queue.showList()
        _ = queue.remove { [1].contains($0.id) }
        #expect(!queue.isHistoryList)
        #expect(queue.queued.isEmpty)
        #expect(queue.presentNext().isEmpty)
    }

    @Test("Removing a row the list is not opened on keeps the list open")
    func removingAnotherRowKeepsList() {
        var queue = queueWithHistory(entry(1), entry(2))
        _ = queue.showList()
        _ = queue.remove { $0.id == 2 }
        #expect(queue.isHistoryList)
        #expect(queue.phase == .expanded)
        #expect(queue.rows.map(\.id) == [1])
    }

    @Test("A held arrival whose row leaves the store does not come back")
    func vanishedHeldArrivalIsDropped() {
        var queue = queueWithHistory(entry(1), entry(2))
        _ = queue.showList()
        _ = queue.present(entry(3, at: 10))
        _ = queue.remove { $0.id == 3 }
        #expect(queue.pendingCount == 0)
        _ = queue.dismiss()
        #expect(queue.queued.isEmpty)
    }

    @Test("The live list collapses back to its pill")
    func liveListCollapses() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.present(entry(2, at: 1))
        _ = queue.showList()
        #expect(!queue.isHistoryList)
        #expect(queue.rows.map(\.id) == [1, 2])
        _ = queue.collapse()
        #expect(queue.phase == .collapsed)
        #expect(queue.current?.id == 1)
        #expect(queue.pendingCount == 1)
    }

    @Test("With nothing ever shown the gesture opens an empty list")
    func emptyListOpens() {
        var queue = IslandQueue()
        #expect(queue.showList() == .showing)
        #expect(queue.phase == .expanded)
        #expect(queue.rows.isEmpty)
        _ = queue.dismiss()
        #expect(queue.phase == .hidden)
    }

    @Test("Clear all empties the history and the held arrivals too")
    func clearAllEmptiesEverything() {
        var queue = queueWithHistory(entry(1), entry(2))
        _ = queue.showList()
        _ = queue.present(entry(3, at: 10))
        _ = queue.clearAll()
        #expect(queue.rows.isEmpty && queue.held.isEmpty && queue.history.isEmpty)
        #expect(!queue.isHistoryList)
        #expect(queue.phase == .hidden)
        _ = queue.showList()
        #expect(queue.rows.isEmpty, "the gesture after a clear opens the empty list")
    }

    @Test("The history keeps the newest twenty")
    func historyIsBounded() {
        var queue = IslandQueue()
        for id in 1...25 {
            _ = queue.present(entry(Int64(id), at: Double(id)))
            _ = queue.dismiss()
        }
        #expect(queue.history.count == IslandQueue.historyLimit)
        #expect(queue.history.first?.id == 25)
        #expect(queue.history.last?.id == 6)
    }
}

@Suite("Island queue identity")
struct IslandQueueIdentityTests {
    @Test("A reused id replaces the stale entry in the history")
    func reusedIDReplacesHistoryEntry() {
        var queue = IslandQueue()
        _ = queue.present(entry(5, at: 0))
        _ = queue.dismiss()
        _ = queue.present(entry(5, at: 30))
        #expect(queue.history.isEmpty, "the old row with this id is gone from the store")
        #expect(queue.current?.notification.deliveredAt == entry(5, at: 30).notification.deliveredAt)
    }

    @Test("A reused id replaces a stale queued entry, so the list holds each id once")
    func reusedIDReplacesQueuedEntry() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.present(entry(5, at: 1))
        _ = queue.present(entry(5, at: 30))
        let ids = queue.rows.map(\.id)
        #expect(ids == [1, 5])
        #expect(Set(ids).count == ids.count)
        #expect(queue.queued.last?.notification.deliveredAt == entry(5, at: 30).notification.deliveredAt)
    }

    @Test("A stale entry on screen closes first and the new one follows")
    func staleCurrentClosesFirst() {
        var queue = IslandQueue()
        _ = queue.present(entry(5, at: 0))
        let change = queue.present(entry(5, at: 30))
        #expect(change.contains(.showing))
        #expect(queue.current == nil)
        #expect(queue.phase == .hidden)
        #expect(queue.history.isEmpty, "a stale row is not remembered under a live id")
        _ = queue.presentNext()
        #expect(queue.current?.notification.deliveredAt == entry(5, at: 30).notification.deliveredAt)
    }

    @Test("The same row delivered twice is shown once")
    func duplicateDeliveryIsIgnored() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        #expect(queue.present(entry(1)).isEmpty)
        #expect(queue.rows.map(\.id) == [1])
        _ = queue.dismiss()
        #expect(queue.present(entry(1)).isEmpty, "a row already in the history is not new")
    }

    @Test("Made up ids are never checked against the store")
    func syntheticIDsAreNotTracked() {
        var queue = IslandQueue()
        _ = queue.present(entry(-1_734_000_000_000))
        _ = queue.present(entry(7, at: 1))
        #expect(queue.trackedRecordIDs == [7])
    }

    @Test("An open detail row that leaves the list is closed")
    func detailRowFollowsRemoval() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.present(entry(2, at: 1))
        _ = queue.showList()
        _ = queue.toggleDetail(for: 2)
        #expect(queue.detailRowID == 2)
        _ = queue.remove { $0.id == 2 }
        #expect(queue.detailRowID == nil)
    }
}

@Suite("Island queue, live list")
struct IslandQueueLiveListTests {
    @Test("A row that arrives while the list is open asks for a redraw of the island")
    func arrivalWhileOpenResizes() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.showList()
        let change = queue.present(entry(2, at: 1))
        #expect(change.contains(.showing))
        #expect(queue.rows.map(\.id) == [1, 2])
    }

    @Test("A row that arrives behind a pill only changes the queue")
    func arrivalBehindPillOnlyQueues() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        let change = queue.present(entry(2, at: 1))
        #expect(change == .queue)
    }

    @Test("Closing the live list replays none of the rows it showed")
    func closingLiveListReplaysNothing() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.present(entry(2, at: 1))
        _ = queue.present(entry(3, at: 2))
        _ = queue.showList()
        _ = queue.dismiss()
        #expect(queue.presentNext().isEmpty)
        #expect(queue.history.map(\.id) == [3, 2, 1])
        #expect(queue.pendingCount == 0)
    }

    @Test("Opening the sender of the first row keeps the list open on the rest")
    func removingFirstRowKeepsListOpen() {
        var queue = IslandQueue()
        _ = queue.present(entry(1, "com.apple.mail"))
        _ = queue.present(entry(2, "com.apple.Safari", at: 1))
        _ = queue.showList()
        let change = queue.remove { $0.notification.bundleIdentifier == "com.apple.mail" }
        #expect(change.contains(.showing))
        #expect(queue.phase == .expanded)
        #expect(queue.rows.map(\.id) == [2])
    }

    @Test("Removing the only row of the list closes it")
    func removingOnlyRowClosesList() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.showList()
        _ = queue.remove { $0.id == 1 }
        #expect(queue.phase == .hidden)
        #expect(queue.rows.isEmpty)
    }

    @Test("An entry works out its headline and detail once")
    func entryHeadlineAndDetail() {
        let titled = entry(1)
        #expect(titled.headline == "Title 1")
        #expect(titled.detail == "Body 1")
        let bare = IslandQueue.Entry(
            notification: IslandNotification(
                id: 2, bundleIdentifier: "x", title: "", subtitle: "", body: "Only a body", deliveredAt: .now
            ),
            appName: "Mail"
        )
        #expect(bare.headline == "Mail")
        #expect(bare.detail == "Only a body")
    }
}
