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
}
