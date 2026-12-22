import AppKit
import CoreGraphics
import Testing
@testable import IslandCore

@Suite("Island layout and text")
struct IslandLayoutTests {

    @Test("The list window is a banner wide with its padding on each side")
    func listWindowWidth() {
        #expect(IslandLayout.listWidth == IslandLayout.bannerWidth + 2 * IslandLayout.listPadding)
        #expect(IslandLayout.bannerWidth == 356)
    }

    @Test("A banner with a title keeps the subtitle and body under it")
    func bannerLinesWithTitle() {
        let note = IslandNotification(
            id: 1, bundleIdentifier: "com.apple.mail", title: "Anna", subtitle: "Offert", body: "Hej Goran",
            deliveredAt: .now
        )
        #expect(note.lines.headline == "Anna")
        #expect(note.lines.detail == "Offert Hej Goran")
    }

    @Test("Without a title the subtitle becomes the headline")
    func bannerLinesWithoutTitle() {
        let note = IslandNotification(
            id: 2, bundleIdentifier: "x", title: "", subtitle: "Subject", body: "Text", deliveredAt: .now
        )
        #expect(note.lines.headline == "Subject")
        #expect(note.lines.detail == "Text")
    }

    @Test("The age label follows the iOS short form")
    func relativeAgeLabels() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(RelativeAge.label(from: now.addingTimeInterval(-20), now: now) == "now")
        #expect(RelativeAge.label(from: now.addingTimeInterval(-20 * 60), now: now) == "20m ago")
        #expect(RelativeAge.label(from: now.addingTimeInterval(-3 * 3600), now: now) == "3h ago")
        #expect(RelativeAge.label(from: now.addingTimeInterval(-2 * 86_400), now: now) == "2d ago")
    }

    @Test("The list height follows the number of visible rows")
    func listHeightFollowsVisibleRows() {
        let eight = IslandLayout.maxListHeight(visibleRows: 8)
        #expect(eight == 8 * IslandLayout.queueRowHeight + 7 * IslandLayout.rowSpacing + IslandLayout.clearAllBand + IslandLayout.clearAllGap)
        #expect(IslandLayout.maxListHeight(visibleRows: 4) < eight)
        #expect(IslandLayout.maxListHeight(visibleRows: 12) > eight)
        #expect(IslandLayout.visibleRowChoices == [4, 6, 8, 10, 12])
        #expect(IslandLayout.visibleRowChoices.contains(IslandLayout.defaultVisibleRows))
    }

    @Test("A point finds its row, and the gap between two rows finds none")
    func rowUnderPoint() {
        let pitch = IslandLayout.rowPitch
        for row in 0..<20 {
            let top = CGFloat(row) * pitch
            #expect(IslandLayout.rowIndex(at: top, count: 20) == row)
            #expect(IslandLayout.rowIndex(at: top + IslandLayout.queueRowHeight - 1, count: 20) == row)
            #expect(IslandLayout.rowIndex(at: top + IslandLayout.queueRowHeight + 1, count: 20) == nil)
        }
        #expect(IslandLayout.rowIndex(at: -1, count: 20) == nil)
        #expect(IslandLayout.rowIndex(at: 20 * pitch, count: 20) == nil, "past the last row")
        #expect(IslandLayout.rowIndex(at: 0, count: 0) == nil)
    }

    @Test("A row is built once the view, or the place under it, has got to it, however long the scroll")
    func reachedRows() {
        let pitch = IslandLayout.rowPitch
        let view = 8 * pitch
        let reached = (-20..<16).filter { IslandLayout.isReached(rowTop: CGFloat($0) * pitch, viewHeight: view) }
        #expect(reached == Array(-20...8))
    }

    @Test("Only the offered row counts are kept")
    func onlyOfferedRowCountsAreKept() {
        for rows in IslandLayout.visibleRowChoices {
            #expect(IslandLayout.clampVisibleRows(rows) == rows)
        }
        #expect(IslandLayout.clampVisibleRows(7) == IslandLayout.defaultVisibleRows)
        #expect(IslandLayout.clampVisibleRows(0) == IslandLayout.defaultVisibleRows)
        #expect(IslandLayout.clampVisibleRows(-3) == IslandLayout.defaultVisibleRows)
    }
}
