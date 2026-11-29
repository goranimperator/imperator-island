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
}
