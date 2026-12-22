import Foundation
import Testing
@testable import IslandCore

@Suite("Notification payload")
struct NotificationPayloadTests {

    private func plist(_ value: Any) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
    }

    @Test("Reads the req dictionary macOS writes")
    func readsTheReqDictionaryMacOSWrites() throws {
        let data = try plist([
            "req": ["titl": "Anna", "subt": "iMessage", "body": "See you at six"]
        ])
        let payload = NotificationPayload.parse(plist: data)
        #expect(payload?.title == "Anna")
        #expect(payload?.subtitle == "iMessage")
        #expect(payload?.body == "See you at six")
    }

    @Test("Reads a shape that wraps req deeper")
    func readsAShapeThatWrapsReqDeeper() throws {
        let data = try plist([
            "app": "com.apple.Mail",
            "notification": ["req": ["titl": "Invoice", "body": "Due today"]]
        ])
        let payload = NotificationPayload.parse(plist: data)
        #expect(payload?.title == "Invoice")
        #expect(payload?.body == "Due today")
    }

    @Test("Accepts a long key spelling")
    func acceptsALongKeySpelling() {
        let payload = NotificationPayload.parse(value: ["title": "Build", "body": "Succeeded"])
        #expect(payload?.title == "Build")
        #expect(payload?.body == "Succeeded")
    }

    @Test("Empty strings do not count")
    func emptyStringsDoNotCount() {
        let payload = NotificationPayload.parse(value: ["req": ["titl": "  ", "body": ""]])
        #expect(payload == nil)
    }

    @Test("Garbage returns nil instead of throwing")
    func garbageReturnsNil() {
        #expect(NotificationPayload.parse(plist: Data("not a plist".utf8)) == nil)
        #expect(NotificationPayload.parse(plist: Data()) == nil)
    }

    @Test("Deep nesting stops at the depth cap")
    func deepNestingStopsAtTheDepthCap() {
        var value: Any = ["titl": "buried"]
        for _ in 0..<20 { value = ["next": value] }
        #expect(NotificationPayload.parse(value: value) == nil)
    }

    @Test("The key paths that go to the log never carry a value")
    func keyPathsHoldNoValues() throws {
        let record: [String: Any] = [
            "req": ["titl": "SECRET title", "body": "SECRET body", "atta": [["name": "SECRET file"], "SECRET item"]],
            "date": Date.now,
            "deep": ["a": ["b": ["c": ["d": ["e": "SECRET depth"]]]]],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: record, format: .binary, options: 0)
        let paths = NotificationPayload.keyPaths(inPlist: data)
        #expect(paths == ["date", "req.atta[].name", "req.body", "req.titl"])
        #expect(NotificationPayload.keyPaths(inPlist: data, limit: 2).count == 2)
        #expect(NotificationPayload.keyPaths(inPlist: Data("SECRET".utf8)).isEmpty, "one string alone is a property list too")
        #expect(NotificationPayload.keyPaths(inPlist: Data("{SECRET".utf8)) == ["unreadable"])
    }
}
