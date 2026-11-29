import Foundation

public actor EventStore {
    private var events: [StoredEvent] = []
    private let fileURL: URL
    private let limit: Int

    public init(fileURL: URL, limit: Int = 500) {
        self.fileURL = fileURL
        self.limit = limit
    }

    public func load() -> [StoredEvent] {
        guard let data = try? Data(contentsOf: fileURL) else { return events }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([StoredEvent].self, from: data) {
            events = Array(decoded.suffix(limit))
        }
        return events
    }

    @discardableResult
    public func append(_ event: StoredEvent) -> [StoredEvent] {
        events.append(event)
        if events.count > limit {
            events.removeFirst(events.count - limit)
        }
        persist()
        return events
    }

    public func all() -> [StoredEvent] {
        events
    }

    public func clear() {
        events.removeAll()
        persist()
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(events) else { return }
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

public struct AskOption: Codable, Sendable, Equatable, Identifiable {
    public var label: String
    public var description: String?
    public var id: String { label }
}

public struct AskQuestion: Codable, Sendable, Equatable, Identifiable {
    public var question: String
    public var header: String?
    public var options: [AskOption]
    public var multiSelect: Bool?
    public var id: String { (header ?? "") + "|" + question }
}

public enum QuestionParser {
    /// Reads the AskUserQuestion tool input. Returns an empty array for any other
    /// tool or any shape it does not recognise, so callers fall back to plain text.
    public static func parse(toolInputJSON: String?) -> [AskQuestion] {
        guard let toolInputJSON, let data = toolInputJSON.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawQuestions = object["questions"] as? [[String: Any]]
        else { return [] }

        return rawQuestions.compactMap { raw in
            guard let question = raw["question"] as? String else { return nil }
            let options = (raw["options"] as? [[String: Any]] ?? []).compactMap { option -> AskOption? in
                guard let label = option["label"] as? String else { return nil }
                return AskOption(label: label, description: option["description"] as? String)
            }
            return AskQuestion(
                question: question,
                header: raw["header"] as? String,
                options: options,
                multiSelect: raw["multiSelect"] as? Bool
            )
        }
    }
}
