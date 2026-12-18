import Foundation

/// The rows Notification Center shows, as far as finding one notification among them needs.
///
/// Notification Center names every row with the id its record has in the store, so the row
/// behind a banner is found by id and never by its text. Notifications that belong
/// together sit folded in a stack, which shows the id of its newest one and has to be
/// unfolded before the others, or that one, can be pressed.
public enum NotificationCenterRows {
    public struct Row: Equatable, Sendable {
        public let id: String
        public let isStack: Bool
        /// Starts with the name of the app. It also holds the text of the notification, so
        /// it is never logged.
        public let label: String

        public init(id: String, isStack: Bool, label: String) {
            self.id = id
            self.isStack = isStack
            self.label = label
        }
    }

    public enum Step: Equatable, Sendable {
        /// The row itself, by its place in the list.
        case press(Int)
        /// A stack that holds the row, or may hold it.
        case unfold(Int)
        case missing
    }

    /// The id of the record, which is also the id of the row.
    public static func id(inPlist data: Data) -> UUID? {
        guard let record = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return id(inRecord: record)
    }

    /// The same, for a row that is already decoded.
    public static func id(inRecord record: [String: Any]) -> UUID? {
        guard let bytes = record["uuid"] as? Data, bytes.count == 16 else { return nil }
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    /// `unfolded` holds the ids of the stacks already tried, so none is tried twice.
    public static func nextStep(
        in rows: [Row],
        toward id: UUID,
        appName: String,
        unfolded: Set<String>
    ) -> Step {
        let isWanted = { (row: Row) in row.id.caseInsensitiveCompare(id.uuidString) == .orderedSame }
        if let index = rows.firstIndex(where: { isWanted($0) && !$0.isStack }) { return .press(index) }
        let stacks = rows.indices.filter { rows[$0].isStack && !unfolded.contains(rows[$0].id) }
        if let index = stacks.first(where: { isWanted(rows[$0]) }) { return .unfold(index) }
        // One app can have several stacks, one for each conversation.
        if let index = stacks.first(where: { rows[$0].label.hasPrefix("\(appName),") }) { return .unfold(index) }
        return .missing
    }
}
