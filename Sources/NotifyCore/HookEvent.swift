import Foundation

public enum EventCategory: String, Codable, Sendable, CaseIterable {
    case permissionRequest
    case question
    case taskComplete
    case error
    case generic

    public var displayName: String {
        switch self {
        case .permissionRequest: return "Needs approval"
        case .question: return "Question"
        case .taskComplete: return "Task complete"
        case .error: return "Error"
        case .generic: return "Claude"
        }
    }

    public var symbolName: String {
        switch self {
        case .permissionRequest: return "lock.shield"
        case .question: return "questionmark.bubble"
        case .taskComplete: return "checkmark.circle"
        case .error: return "exclamationmark.triangle"
        case .generic: return "bell"
        }
    }
}

public struct HookPayload: Sendable, Equatable {
    public var hookEventName: String
    public var sessionId: String?
    public var cwd: String?
    public var transcriptPath: String?
    public var permissionMode: String?
    public var promptId: String?
    public var message: String?
    public var title: String?
    public var notificationType: String?
    public var toolName: String?
    public var toolInputJSON: String?
    public var permissionSuggestionsJSON: String?
    public var error: String?
    public var errorDetails: String?
    public var lastAssistantMessage: String?
    public var stopHookActive: Bool
    public var unknownKeys: [String]

    public init(
        hookEventName: String,
        sessionId: String? = nil,
        cwd: String? = nil,
        transcriptPath: String? = nil,
        permissionMode: String? = nil,
        promptId: String? = nil,
        message: String? = nil,
        title: String? = nil,
        notificationType: String? = nil,
        toolName: String? = nil,
        toolInputJSON: String? = nil,
        permissionSuggestionsJSON: String? = nil,
        error: String? = nil,
        errorDetails: String? = nil,
        lastAssistantMessage: String? = nil,
        stopHookActive: Bool = false,
        unknownKeys: [String] = []
    ) {
        self.hookEventName = hookEventName
        self.sessionId = sessionId
        self.cwd = cwd
        self.transcriptPath = transcriptPath
        self.permissionMode = permissionMode
        self.promptId = promptId
        self.message = message
        self.title = title
        self.notificationType = notificationType
        self.toolName = toolName
        self.toolInputJSON = toolInputJSON
        self.permissionSuggestionsJSON = permissionSuggestionsJSON
        self.error = error
        self.errorDetails = errorDetails
        self.lastAssistantMessage = lastAssistantMessage
        self.stopHookActive = stopHookActive
        self.unknownKeys = unknownKeys
    }

    public enum DecodeError: Error, Equatable {
        case notAnObject
        case missingEventName
    }

    static let knownKeys: Set<String> = [
        "hook_event_name", "session_id", "cwd", "transcript_path", "permission_mode",
        "prompt_id", "message", "title", "notification_type", "tool_name", "tool_input",
        "permission_suggestions", "error", "error_details", "last_assistant_message",
        "stop_hook_active"
    ]

    /// Never throws on unknown or wrongly typed fields. A hook event that arrives
    /// slightly malformed still becomes a notification instead of vanishing.
    public static func decode(_ data: Data) throws -> HookPayload {
        guard let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [String: Any] else {
            throw DecodeError.notAnObject
        }
        guard let name = stringValue(object["hook_event_name"]) else {
            throw DecodeError.missingEventName
        }
        let unknown = object.keys.filter { !knownKeys.contains($0) }.sorted()
        return HookPayload(
            hookEventName: name,
            sessionId: stringValue(object["session_id"]),
            cwd: stringValue(object["cwd"]),
            transcriptPath: stringValue(object["transcript_path"]),
            permissionMode: stringValue(object["permission_mode"]),
            promptId: stringValue(object["prompt_id"]),
            message: stringValue(object["message"]),
            title: stringValue(object["title"]),
            notificationType: stringValue(object["notification_type"]),
            toolName: stringValue(object["tool_name"]),
            toolInputJSON: jsonString(object["tool_input"]),
            permissionSuggestionsJSON: jsonString(object["permission_suggestions"]),
            error: stringValue(object["error"]),
            errorDetails: stableString(object["error_details"]),
            lastAssistantMessage: stringValue(object["last_assistant_message"]),
            stopHookActive: (object["stop_hook_active"] as? Bool) ?? false,
            unknownKeys: unknown
        )
    }

    private static func stringValue(_ value: Any?) -> String? {
        switch value {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        case let b as Bool: return b ? "true" : "false"
        case nil, is NSNull: return nil
        default: return nil
        }
    }

    private static func stableString(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        return jsonString(value)
    }

    private static func jsonString(_ value: Any?) -> String? {
        guard let value, !(value is NSNull) else { return nil }
        if let s = value as? String { return s }
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8)
        else { return nil }
        return text
    }

    public var projectName: String {
        guard let cwd, !cwd.isEmpty else { return "Claude" }
        let name = URL(fileURLWithPath: cwd).lastPathComponent
        guard !name.isEmpty, name != "/" else { return "Claude" }
        return name
    }
}

public struct StoredEvent: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var receivedAt: Date
    public var category: EventCategory
    public var hookEventName: String
    public var sessionId: String?
    public var projectName: String
    public var cwd: String?
    public var title: String
    public var body: String
    public var detail: String?
    public var toolName: String?
    public var notificationType: String?
    public var errorCode: String?
    public var transcriptPath: String?

    public init(
        id: UUID = UUID(),
        receivedAt: Date = Date(),
        category: EventCategory,
        hookEventName: String,
        sessionId: String?,
        projectName: String,
        cwd: String?,
        title: String,
        body: String,
        detail: String? = nil,
        toolName: String? = nil,
        notificationType: String? = nil,
        errorCode: String? = nil,
        transcriptPath: String? = nil
    ) {
        self.id = id
        self.receivedAt = receivedAt
        self.category = category
        self.hookEventName = hookEventName
        self.sessionId = sessionId
        self.projectName = projectName
        self.cwd = cwd
        self.title = title
        self.body = body
        self.detail = detail
        self.toolName = toolName
        self.notificationType = notificationType
        self.errorCode = errorCode
        self.transcriptPath = transcriptPath
    }
}
