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

    @Test("Only the offered row counts are kept")
    func onlyOfferedRowCountsAreKept() {
        for rows in IslandLayout.visibleRowChoices {
            #expect(IslandLayout.clampVisibleRows(rows) == rows)
        }
        #expect(IslandLayout.clampVisibleRows(7) == IslandLayout.defaultVisibleRows)
        #expect(IslandLayout.clampVisibleRows(0) == IslandLayout.defaultVisibleRows)
        #expect(IslandLayout.clampVisibleRows(-3) == IslandLayout.defaultVisibleRows)
    }

    @Test("An opened row is measured from the text it draws")
    func openedRowUsesOpenText() {
        let subtitleOnly = IslandNotification(
            id: 1, bundleIdentifier: "x", title: "T", subtitle: String(repeating: "word ", count: 80), body: "", deliveredAt: .now
        )
        let withBody = IslandNotification(
            id: 2, bundleIdentifier: "x", title: "T", subtitle: "S", body: "B", deliveredAt: .now
        )
        #expect(subtitleOnly.lines.openText == subtitleOnly.subtitle)
        #expect(withBody.lines.openText == "B")
        let tall = IslandLayout.detailRowHeight(text: subtitleOnly.lines.openText, width: 200)
        let short = IslandLayout.detailRowHeight(text: withBody.lines.openText, width: 200)
        #expect(tall > short)
        #expect(short >= IslandLayout.queueRowHeight)
    }

    @Test("A drag is more than four points either way")
    func dragSlop() {
        let origin = CGPoint(x: 100, y: 100)
        #expect(!IslandSwipe.hasMoved(from: origin, to: CGPoint(x: 104, y: 96)))
        #expect(IslandSwipe.hasMoved(from: origin, to: CGPoint(x: 104.5, y: 100)))
        #expect(IslandSwipe.hasMoved(from: origin, to: CGPoint(x: 100, y: 95)))
    }
}
