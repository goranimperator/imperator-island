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

/// The same numbers on every run, so a failure can be run again.
private struct SeededNumbers: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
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
        #expect(queue.rows.map(\.recordID) == [1, 2])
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
        #expect(queue.history.map(\.recordID) == [2, 1], "the history stays for the next gesture")
    }

    @Test("A live arrival while the history list is open survives the close")
    func liveArrivalSurvivesClose() {
        var queue = queueWithHistory(entry(1), entry(2))
        _ = queue.showList()
        let change = queue.present(entry(3, at: 10))
        #expect(change == .queue)
        #expect(queue.rows.map(\.recordID) == [1, 2], "the list keeps drawing the history")
        #expect(queue.pendingCount == 1, "the badge counts the live arrival")
        #expect(queue.trackedRecordIDs.contains(3), "the held arrival is checked against the store")

        _ = queue.dismiss()
        #expect(!queue.isHistoryList)
        #expect(queue.queued.map(\.recordID) == [3])
        _ = queue.presentNext()
        #expect(queue.current?.recordID == 3)
        #expect(queue.phase == .collapsed)
    }

    @Test("Opening the sender of the first row keeps the history list open on the rest")
    func openingSenderKeepsHistoryList() {
        var queue = queueWithHistory(entry(1, "com.apple.mail"), entry(2, "com.apple.Safari"))
        _ = queue.showList()
        #expect(queue.current?.recordID == 1)
        _ = queue.remove { $0.notification.bundleIdentifier == "com.apple.mail" }
        #expect(queue.isHistoryList)
        #expect(queue.phase == .expanded)
        #expect(queue.rows.map(\.recordID) == [2])
        #expect(queue.history.map(\.recordID) == [2], "Mail's row was seen, Safari's stays in the history")
        _ = queue.remove { $0.notification.bundleIdentifier == "com.apple.Safari" }
        #expect(queue.phase == .hidden, "the last row takes the list with it")
        #expect(queue.presentNext().isEmpty)
    }

    @Test("A history row that leaves the store stays in the open list")
    func vanishedRowStaysInHistoryList() {
        var queue = queueWithHistory(entry(1), entry(2))
        _ = queue.showList()
        #expect(queue.trackedRecordIDs.isEmpty, "the history is what was shown, not what the store holds")
        #expect(queue.removeVanished(recordIDs: [1]).isEmpty)
        #expect(queue.isHistoryList)
        #expect(queue.rows.map(\.recordID) == [1, 2])
    }

    @Test("Removing a row the list is not opened on keeps the list open")
    func removingAnotherRowKeepsList() {
        var queue = queueWithHistory(entry(1), entry(2))
        _ = queue.showList()
        _ = queue.remove { $0.recordID == 2 }
        #expect(queue.isHistoryList)
        #expect(queue.phase == .expanded)
        #expect(queue.rows.map(\.recordID) == [1])
    }

    @Test("A held arrival whose row leaves the store does not come back")
    func vanishedHeldArrivalIsDropped() {
        var queue = queueWithHistory(entry(1), entry(2))
        _ = queue.showList()
        _ = queue.present(entry(3, at: 10))
        _ = queue.removeVanished(recordIDs: [3])
        #expect(queue.pendingCount == 0)
        _ = queue.dismiss()
        #expect(queue.queued.isEmpty)
    }

    @Test("A row that came while the screen was locked keeps its place in the open list")
    func rowFromTheLockKeepsItsPlace() {
        var queue = IslandQueue()
        _ = queue.showList()
        _ = queue.setPaused(true)
        _ = queue.present(entry(1))
        _ = queue.setPaused(false)
        #expect(queue.rows.map(\.recordID) == [1], "the list draws it at once")
        let change = queue.present(entry(2, at: 1))
        #expect(change == [.queue, .showing])
        #expect(queue.phase == .expanded, "the list stays a list")
        #expect(queue.rows.map(\.recordID) == [1, 2])
    }

    /// The window can only turn into a banner from these two. One banner never replaces
    /// another in place, and a list with rows never shrinks to a banner.
    @Test("A banner comes up from nothing or takes over the empty list", arguments: 1...20 as ClosedRange<UInt64>)
    func bannerComesFromNothing(seed: UInt64) {
        var numbers = SeededNumbers(state: seed)
        var queue = IslandQueue()
        var banners = 0
        for step in 0..<500 {
            let before = queue.phase
            let wasEmpty = queue.rows.isEmpty
            let id = Int64.random(in: 1...8, using: &numbers)
            let change: IslandQueue.Change
            switch Int.random(in: 0..<13, using: &numbers) {
            case 0, 1, 2: change = queue.present(entry(id, id.isMultiple(of: 2) ? "com.apple.mail" : "com.apple.Safari", at: Double(step)))
            case 3: change = queue.expand()
            case 4: change = queue.showList()
            case 5:
                queue.beginDismiss()
                change = []
            case 6: change = queue.dismiss()
            case 7: change = queue.remove { $0.recordID == id }
            case 8: change = queue.removeVanished(recordIDs: [id])
            case 9: change = queue.setPaused(true)
            case 10: change = queue.setPaused(false)
            case 11: change = queue.presentNext()
            default: change = queue.clearAll()
            }
            guard change.contains(.showing), queue.phase == .collapsed else { continue }
            banners += 1
            #expect(before == .hidden || (before == .expanded && wasEmpty))
        }
        #expect(banners > 10, "the steps bring up banners at all")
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
        #expect(queue.history.first?.recordID == 25)
        #expect(queue.history.last?.recordID == 6)
    }
}

@Suite("Island queue identity")
struct IslandQueueIdentityTests {
    @Test("A reused id keeps what was already shown")
    func reusedIDKeepsHistory() {
        var queue = IslandQueue()
        for second in 0..<5 {
            _ = queue.present(entry(14, at: Double(second * 60)))
            _ = queue.dismiss()
        }
        #expect(queue.history.count == 5)
        _ = queue.showList()
        #expect(Set(queue.rows.map(\.id)).count == 5, "every row of a list has an id of its own")
    }

    @Test("A reused id replaces an entry that still waited under it")
    func reusedIDReplacesQueuedEntry() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.present(entry(5, at: 1))
        _ = queue.present(entry(5, at: 30))
        let ids = queue.rows.map(\.recordID)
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
        #expect(queue.history.count == 1, "it was shown, so it is in the history")
        _ = queue.presentNext()
        #expect(queue.current?.notification.deliveredAt == entry(5, at: 30).notification.deliveredAt)
    }

    @Test("The same row delivered twice is shown once")
    func duplicateDeliveryIsIgnored() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        #expect(queue.present(entry(1)).isEmpty)
        #expect(queue.rows.map(\.recordID) == [1])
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
        #expect(queue.rows.map(\.recordID) == [1, 2])
    }

    @Test("A row that arrives behind a pill only changes the queue")
    func arrivalBehindPillOnlyQueues() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        let change = queue.present(entry(2, at: 1))
        #expect(change == .queue)
    }

    @Test("A row that leaves the store redraws the island only when the list draws it")
    func vanishedRowBehindPillOnlyQueues() {
        var queue = IslandQueue()
        for id in 1...3 { _ = queue.present(entry(Int64(id), at: Double(id))) }
        #expect(queue.removeVanished(recordIDs: [3]) == .queue, "behind a pill nothing on screen changed")
        _ = queue.showList()
        #expect(queue.removeVanished(recordIDs: [2]) == [.queue, .showing])
        #expect(queue.rows.map(\.recordID) == [1])
    }

    @Test("Opening the sender of a banner leaves nothing in the history")
    func openingSenderOfBannerForgetsIt() {
        var queue = IslandQueue()
        _ = queue.present(entry(1, "com.apple.mail"))
        _ = queue.remove { $0.notification.bundleIdentifier == "com.apple.mail" }
        #expect(queue.phase == .hidden)
        #expect(queue.history.isEmpty, "it has been read")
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
        #expect(queue.history.map(\.recordID) == [3, 2, 1])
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
        #expect(queue.rows.map(\.recordID) == [2])
    }

    @Test("Removing the only row of the list closes it")
    func removingOnlyRowClosesList() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.showList()
        _ = queue.remove { $0.recordID == 1 }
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

@Suite("Island queue, on the way out")
struct IslandQueueDismissingTests {
    @Test("Opening another app while the list fades out does not keep it")
    func removalDoesNotCancelTheClose() {
        var queue = IslandQueue()
        _ = queue.present(entry(1, "com.apple.mail"))
        _ = queue.present(entry(2, "com.apple.Safari", at: 1))
        _ = queue.showList()
        queue.beginDismiss()
        _ = queue.remove { $0.notification.bundleIdentifier == "com.apple.Safari" }
        #expect(queue.isDismissing)
        _ = queue.dismiss()
        #expect(queue.phase == .hidden)
        #expect(!queue.isDismissing)
        #expect(queue.presentNext().isEmpty)
    }

    @Test("An arrival while the list fades out is shown afterwards, not counted as seen")
    func arrivalDuringTheClose() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.showList()
        queue.beginDismiss()
        #expect(queue.present(entry(2, at: 1)) == .queue)
        #expect(queue.pendingCount == 1)
        _ = queue.dismiss()
        #expect(queue.history.map(\.recordID) == [1])
        _ = queue.presentNext()
        #expect(queue.current?.recordID == 2)
    }

    @Test("Asking for the list while it fades out keeps it, with what arrived")
    func askingAgainKeepsTheList() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.showList()
        queue.beginDismiss()
        _ = queue.present(entry(2, at: 1))
        #expect(queue.showList().contains(.showing))
        #expect(!queue.isDismissing)
        #expect(queue.rows.map(\.recordID) == [1, 2])
    }

    @Test("A list that loses its last row while it fades out leaves nothing stuck")
    func lastRowRemovedDuringTheClose() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.showList()
        queue.beginDismiss()
        _ = queue.present(entry(2, "com.apple.Safari", at: 1))
        _ = queue.remove { $0.notification.bundleIdentifier == "com.apple.mail" }
        #expect(queue.phase == .hidden)
        #expect(!queue.isDismissing)
        _ = queue.presentNext()
        #expect(queue.current?.recordID == 2)
    }
}

@Suite("Island queue, screen out of sight")
struct IslandQueuePausedTests {
    @Test("Arrivals wait while the screen is locked, with the badge on, and follow in order")
    func arrivalsWait() {
        var queue = IslandQueue()
        #expect(queue.setPaused(true).isEmpty)
        #expect(queue.present(entry(1)) == .queue)
        #expect(queue.present(entry(2, at: 1)) == .queue)
        #expect(queue.current == nil)
        #expect(queue.phase == .hidden)
        #expect(queue.pendingCount == 2)
        #expect(queue.presentNext().isEmpty)
        #expect(queue.setPaused(false).contains(.showing))
        #expect(queue.current?.recordID == 1)
        #expect(queue.pendingCount == 1)
    }

    @Test("A banner that was up when the screen locked is not followed by the next")
    func nextWaitsForTheUnlock() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.present(entry(2, at: 1))
        _ = queue.setPaused(true)
        _ = queue.dismiss()
        #expect(queue.presentNext().isEmpty)
        _ = queue.setPaused(false)
        #expect(queue.current?.recordID == 2)
    }

    @Test("The end of a pause leaves an open list alone")
    func unlockKeepsOpenList() {
        var queue = queueWithHistory(entry(1), entry(2))
        _ = queue.showList()
        _ = queue.setPaused(true)
        _ = queue.present(entry(3, at: 10))
        #expect(queue.setPaused(false).isEmpty)
        #expect(queue.isHistoryList)
    }
}

@Suite("Repeated notifications")
struct RepeatFilterTests {
    private func note(_ subtitle: String = "", at second: Double) -> IslandNotification {
        IslandNotification(
            id: Int64(second * 10) + 1,
            bundleIdentifier: "com.apple.reminders",
            title: "Stand up",
            subtitle: subtitle,
            body: "Now",
            deliveredAt: Date(timeIntervalSinceReferenceDate: 800_000_000 + second)
        )
    }

    @Test("The same text within a moment is one notification")
    func repostIsARepeat() {
        var filter = RepeatFilter()
        let answers = [filter.isRepeat(note(at: 0)), filter.isRepeat(note(at: 0.8))]
        #expect(answers == [false, true])
    }

    @Test("The same text half an hour later is another one, also when both are read at once")
    func laterReminderIsNotARepeat() {
        var filter = RepeatFilter()
        let answers = [filter.isRepeat(note(at: 0)), filter.isRepeat(note(at: 1800))]
        #expect(answers == [false, false])
    }

    @Test("Another subtitle is another notification")
    func subtitleCounts() {
        var filter = RepeatFilter()
        let answers = [filter.isRepeat(note("Room A", at: 0)), filter.isRepeat(note("Room B", at: 0.5))]
        #expect(answers == [false, false])
    }
}

@Suite("Clear one row")
struct ClearOneRowTests {
    private func rowIDs(_ queue: IslandQueue) -> [Int64] {
        ([queue.current].compactMap { $0 } + queue.queued).map(\.recordID)
    }

    @Test("A row cleared in a live list goes, and the other rows stay in order")
    func liveList() {
        var queue = IslandQueue()
        _ = queue.present(entry(1))
        _ = queue.present(entry(2, at: 1))
        _ = queue.present(entry(3, at: 2))
        _ = queue.showList()
        #expect(rowIDs(queue) == [1, 2, 3])
        let target = entry(2, at: 1)
        let change = queue.remove { $0.id == target.id }
        #expect(!change.isEmpty)
        #expect(rowIDs(queue) == [1, 3])
        #expect(queue.phase == .expanded)
    }

    @Test("The top row cleared in a live list does not come back when the list opens again")
    func topRowOfLiveList() {
        var queue = IslandQueue()
        for id in 1...3 { _ = queue.present(entry(Int64(id), at: Double(id))) }
        _ = queue.showList()
        _ = queue.remove { $0.recordID == 1 }
        #expect(queue.history.isEmpty)
        _ = queue.dismiss()
        _ = queue.showList()
        #expect(rowIDs(queue) == [2, 3])
    }

    @Test("A row cleared in the history list leaves the history without it")
    func historyList() {
        var queue = queueWithHistory(entry(1), entry(2, at: 1))
        _ = queue.present(entry(3, at: 2))
        _ = queue.dismiss()
        _ = queue.showList()
        #expect(queue.isHistoryList)
        let before = rowIDs(queue)
        #expect(before.count == 3)
        let target = entry(2, at: 1)
        _ = queue.remove { $0.id == target.id }
        #expect(rowIDs(queue).count == 2)
        #expect(!rowIDs(queue).contains(2))
        #expect(!queue.history.contains { $0.id == target.id })
    }

    @Test("Clearing the last row closes a history list")
    func lastRow() {
        var queue = queueWithHistory(entry(1), entry(2, at: 1))
        _ = queue.showList()
        for id in rowIDs(queue) {
            _ = queue.remove { $0.recordID == id }
        }
        #expect(queue.phase == .hidden)
    }
}
