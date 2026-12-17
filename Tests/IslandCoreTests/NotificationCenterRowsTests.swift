import Foundation
import Testing
@testable import IslandCore

@Suite("The row in Notification Center")
struct NotificationCenterRowsTests {
    private typealias Row = NotificationCenterRows.Row

    private let wanted = UUID(uuidString: "494E3FE2-0FE6-4E38-B997-B11211921F60")!
    private let other = "D4737F36-17FC-4217-9589-C9D616521280"

    private func step(_ rows: [Row], unfolded: Set<String> = []) -> NotificationCenterRows.Step {
        NotificationCenterRows.nextStep(in: rows, toward: wanted, appName: "Telegram", unfolded: unfolded)
    }

    @Test("The id is read from the bytes of the record")
    func id() throws {
        let bytes = withUnsafeBytes(of: wanted.uuid) { Data($0) }
        let record = try PropertyListSerialization.data(fromPropertyList: ["uuid": bytes], format: .binary, options: 0)
        #expect(NotificationCenterRows.id(inPlist: record) == wanted)
        let short = try PropertyListSerialization.data(fromPropertyList: ["uuid": Data([1, 2])], format: .binary, options: 0)
        #expect(NotificationCenterRows.id(inPlist: short) == nil)
        #expect(NotificationCenterRows.id(inPlist: Data([0])) == nil)
    }

    @Test("A row of its own is pressed, whatever the case of its id")
    func press() {
        let rows = [
            Row(id: other, isStack: false, label: "Telegram, Anna, Hello"),
            Row(id: wanted.uuidString.lowercased(), isStack: false, label: "Telegram, Bo, Hello"),
        ]
        #expect(step(rows) == .press(1))
    }

    @Test("The same text with another id is not pressed")
    func sameText() {
        #expect(step([Row(id: other, isStack: false, label: "Telegram, Bo, Hello")]) == .missing)
    }

    @Test("A stack is unfolded, also when its newest notification is the wanted one")
    func stackOnTop() {
        let rows = [
            Row(id: other, isStack: true, label: "Telegram, Anna, Hello, stacked"),
            Row(id: wanted.uuidString, isStack: true, label: "Telegram, Bo, Hello, stacked"),
        ]
        #expect(step(rows) == .unfold(1))
    }

    @Test("Only stacks of the same app are tried, and each one once")
    func otherStacks() {
        let rows = [
            Row(id: "A", isStack: true, label: "Telegram Lite, Anna, Hello, stacked"),
            Row(id: "B", isStack: true, label: "Telegram, Anna, Hello, stacked"),
            Row(id: "C", isStack: true, label: "Telegram, Bo, Hello, stacked"),
        ]
        #expect(step(rows) == .unfold(1))
        #expect(step(rows, unfolded: ["B"]) == .unfold(2))
        #expect(step(rows, unfolded: ["B", "C"]) == .missing)
        #expect(step([]) == .missing)
    }
}
