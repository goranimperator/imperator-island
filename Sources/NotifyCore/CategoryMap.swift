import Foundation

/// One table, one place to change how hooks map to the three user facing
/// categories. Edit this file only.
public enum CategoryMap {

    public static let permissionNotificationTypes: Set<String> = ["permission_prompt"]
    public static let questionNotificationTypes: Set<String> = [
        "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"
    ]
    public static let completeNotificationTypes: Set<String> = ["agent_completed"]

    public static func category(for payload: HookPayload) -> EventCategory {
        switch payload.hookEventName {
        case "PermissionRequest":
            return .permissionRequest
        case "Stop":
            return .taskComplete
        case "StopFailure":
            return .error
        case "Notification":
            guard let type = payload.notificationType else { return .generic }
            if permissionNotificationTypes.contains(type) { return .permissionRequest }
            if questionNotificationTypes.contains(type) { return .question }
            if completeNotificationTypes.contains(type) { return .taskComplete }
            return .generic
        default:
            return .generic
        }
    }

    public static func title(for payload: HookPayload, category: EventCategory) -> String {
        switch category {
        case .permissionRequest:
            if let toolName = payload.toolName, !toolName.isEmpty {
                return "Allow \(toolName)?"
            }
            return "Needs approval"
        case .question:
            return payload.title?.isEmpty == false ? payload.title! : "Question"
        case .taskComplete:
            return "Task complete"
        case .error:
            return "Error"
        case .generic:
            return payload.title?.isEmpty == false ? payload.title! : "Claude"
        }
    }

    public static func body(for payload: HookPayload, category: EventCategory) -> String {
        switch category {
        case .permissionRequest:
            return payload.toolName.map { "\($0) wants to run in \(payload.projectName)" } ?? "A tool needs your approval"
        case .question:
            return payload.message ?? "Claude needs an answer"
        case .taskComplete:
            return payload.lastAssistantMessage ?? "Waiting for you"
        case .error:
            return errorDescription(payload.error)
        case .generic:
            return payload.message ?? payload.lastAssistantMessage ?? "Claude sent a notification"
        }
    }

    public static func errorDescription(_ code: String?) -> String {
        switch code {
        case "rate_limit": return "Rate limit reached"
        case "authentication_failed": return "Authentication failed"
        case "oauth_org_not_allowed": return "This organization is not allowed"
        case "account_on_hold": return "Account on hold"
        case "billing_error": return "Billing problem"
        case "invalid_request": return "Invalid request"
        case "model_not_found": return "Model not found"
        case "server_error": return "Server error"
        case "max_output_tokens": return "Output limit reached"
        case "cloud_credential_error": return "Cloud credential error"
        case "unknown": return "Unknown error"
        case let other?: return other.replacingOccurrences(of: "_", with: " ").capitalized
        case nil: return "Session failed"
        }
    }

    public static func storedEvent(from payload: HookPayload, at date: Date = Date()) -> StoredEvent {
        let category = category(for: payload)
        let detail: String?
        switch category {
        case .permissionRequest:
            detail = payload.toolInputJSON
        case .taskComplete, .generic:
            detail = payload.lastAssistantMessage ?? payload.message
        case .question:
            detail = payload.message
        case .error:
            detail = payload.errorDetails ?? payload.lastAssistantMessage
        }
        return StoredEvent(
            receivedAt: date,
            category: category,
            hookEventName: payload.hookEventName,
            sessionId: payload.sessionId,
            projectName: payload.projectName,
            cwd: payload.cwd,
            title: title(for: payload, category: category),
            body: body(for: payload, category: category),
            detail: detail,
            toolName: payload.toolName,
            notificationType: payload.notificationType,
            errorCode: payload.error,
            transcriptPath: payload.transcriptPath
        )
    }
}
