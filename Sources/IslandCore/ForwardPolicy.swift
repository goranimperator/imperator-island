import Foundation

/// What a forwarded notification carries.
public enum ForwardContent: String, CaseIterable, Identifiable, Codable, Sendable {
    case full
    case titleOnly
    case appNameOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .full: "Title and text"
        case .titleOnly: "Title only"
        case .appNameOnly: "App name only"
        }
    }

    public var note: String {
        switch self {
        case .full: "Sends the headline and the text. The text can hold private things."
        case .titleOnly: "Sends the app and the headline. The text stays on this Mac."
        case .appNameOnly: "Sends only which app sent something. Nothing else leaves this Mac."
        }
    }
}

/// What the user chose for sending notifications to the iPhone. Off, and no app chosen, until
/// the user says otherwise.
public struct ForwardSettings: Equatable, Codable, Sendable {
    public static let storageKey = "forwardSettings"

    public var isEnabled = false
    /// Bundle identifiers, lowercased.
    public var apps: Set<String> = []
    public var content: ForwardContent = .titleOnly
    /// Send only while the Mac is locked, asleep or left alone, so a notification you are
    /// looking at is not sent to the phone as well.
    public var onlyWhenAway = true

    public init() {}

    public func isChosen(_ bundleIdentifier: String) -> Bool {
        apps.contains(bundleIdentifier.lowercased())
    }

    public mutating func set(_ bundleIdentifier: String, chosen: Bool) {
        let key = bundleIdentifier.lowercased()
        if chosen { apps.insert(key) } else { apps.remove(key) }
    }
}

/// What the Mac is doing when a notification arrives.
public struct ForwardContext: Sendable {
    public var isAway: Bool
    public var now: Date
    /// This app's own bundle identifier: its notifications are never forwarded.
    public var ownBundleIdentifier: String

    public init(isAway: Bool, now: Date, ownBundleIdentifier: String) {
        self.isAway = isAway
        self.now = now
        self.ownBundleIdentifier = ownBundleIdentifier
    }
}

public enum ForwardSkip: Equatable, Sendable {
    case disabled
    case ownApp
    /// The notification is the forwarded text coming back as a Messages notification.
    case echo
    case appNotChosen
    case notAway
    /// Delivered a while ago: the app was closed, or the Mac was asleep, and the phone has
    /// been told about it by other means or does not need to hear it now.
    case stale
    case nothingToSay
}

public enum ForwardDecision: Equatable, Sendable {
    case send(String)
    case skip(ForwardSkip)
}

/// Whether a notification goes to the iPhone, and what is sent. Pure, so the rules that
/// keep private text on the Mac are tested and not hoped for.
public enum ForwardPolicy {
    /// A notification older than this is not sent. The reader hands over what arrived while
    /// the app was closed, and an hour old news is not what the phone is for.
    public static let maxAge: TimeInterval = 120
    /// The Mac counts as left alone after this long without a key or a mouse movement.
    public static let idleAwaySeconds: TimeInterval = 120

    public static func decide(
        _ notification: IslandNotification,
        appName: String,
        settings: ForwardSettings,
        context: ForwardContext,
        echo: ForwardEcho
    ) -> ForwardDecision {
        guard settings.isEnabled else { return .skip(.disabled) }
        if notification.bundleIdentifier.caseInsensitiveCompare(context.ownBundleIdentifier) == .orderedSame {
            return .skip(.ownApp)
        }
        if echo.isEcho(notification, at: context.now) { return .skip(.echo) }
        if context.now.timeIntervalSince(notification.deliveredAt) > maxAge { return .skip(.stale) }
        guard settings.isChosen(notification.bundleIdentifier) else { return .skip(.appNotChosen) }
        if settings.onlyWhenAway, !context.isAway { return .skip(.notAway) }
        guard let text = ForwardPayload.text(for: notification, appName: appName, content: settings.content) else {
            return .skip(.nothingToSay)
        }
        return .send(text)
    }
}
