import Testing

@testable import IslandCore

@Suite("Notification text")
struct NotificationTextTests {
    @Test("Every line break becomes one space", arguments: ["a\nb", "a\r\nb", "a\n\nb", "a\n  \nb", "a \n b", "\na\nb\n"])
    func lineBreaks(text: String) {
        #expect(NotificationText.summary(text) == "a b")
    }

    @Test("Text past the limit ends in an ellipsis")
    func longText() {
        #expect(NotificationText.summary("one two three", limit: 8) == "one two\u{2026}")
        #expect(NotificationText.summary("one two", limit: 7) == "one two")
    }
}
