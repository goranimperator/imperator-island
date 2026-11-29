import AppKit
import CoreGraphics
import Testing
@testable import IslandCore

@Suite("Island layout and text")
struct IslandLayoutTests {

    @Test("Width grows with the text")
    func widthGrowsWithText() {
        let short = IslandLayout.collapsedWidth(title: "Done", summary: "")
        let long = IslandLayout.collapsedWidth(
            title: "Bounce finished",
            summary: "Song: Imperator Theme, bounce to Shared"
        )
        #expect(long > short)
        #expect(short >= IslandLayout.collapsedMinWidth)
    }

    @Test("Width is clamped to the maximum")
    func widthIsClampedToTheMaximum() {
        let huge = IslandLayout.collapsedWidth(
            title: String(repeating: "long ", count: 60),
            summary: String(repeating: "body ", count: 60)
        )
        #expect(huge == IslandLayout.collapsedMaxWidth)
        #expect(IslandLayout.collapsedMaxWidth == 300)
    }

    @Test("Real world labels fit without truncation")
    func realWorldLabelsFitWithoutTruncation() {
        let cases = [
            ("Task complete", "All checks passed"),
            ("Anna", "See you at six"),
            ("Bounce finished", "Song: Imperator Theme")
        ]
        for (title, summary) in cases {
            let width = IslandLayout.collapsedWidth(title: title, summary: summary)
            let titleWidth = (title as NSString)
                .size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width
            let bodyWidth = (summary as NSString)
                .size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width
            #expect(width > ceil(max(titleWidth, bodyWidth)), "\(title) would truncate")
            #expect(width < IslandLayout.collapsedMaxWidth, "\(title) hit the clamp")
        }
    }

    @Test("Expanded width is never narrower than collapsed")
    func expandedWidthIsNeverNarrowerThanCollapsed() {
        #expect(IslandLayout.expandedWidth(collapsedWidth: 200) >= 200)
        #expect(IslandLayout.expandedWidth(collapsedWidth: 120) == IslandLayout.expandedMinWidth)
        #expect(IslandLayout.expandedWidth(collapsedWidth: 400) == IslandLayout.collapsedMaxWidth)
        #expect(IslandLayout.expandedMinWidth <= IslandLayout.collapsedMaxWidth)
    }

    @Test("Summary is cut at the character budget")
    func summaryIsCutAtTheCharacterBudget() {
        let summary = NotificationText.summary(String(repeating: "a", count: NotificationText.collapsedBodyCharacters * 2))
        #expect(summary.count == NotificationText.collapsedBodyCharacters + 1, "cut text ends with one ellipsis")
        #expect(summary.hasSuffix("\u{2026}"))
    }

    @Test("Summary flattens newlines")
    func summaryFlattensNewlines() {
        #expect(NotificationText.summary("first\nsecond") == "first second")
    }
}
