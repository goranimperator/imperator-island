import Foundation

/// What the banners and rows are made of, the same three choices as the folder panel in
/// Imperator Dock Folders. Stored as the raw value under `storageKey`. Glass is the default.
public enum IslandBackground: String, CaseIterable, Identifiable, Sendable {
    /// Clear Liquid Glass, tinted darker as the Liquid Glass slider in System Settings,
    /// Appearance moves toward Tinted.
    case glass
    /// The same clear glass, with a thin black fill under it instead of the tint, so
    /// nothing is frosted or blurred and the text still has something dark behind it.
    case darkGlass
    /// Frosted glass: `.regular`, which always frosts what is behind it.
    case frost
    /// Frosted glass over a dark fill.
    case darkFrost

    public static let storageKey = "islandBackground"
    public static let `default` = IslandBackground.glass

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .glass: "Glass"
        case .darkGlass: "Dark glass"
        case .frost: "Frost"
        case .darkFrost: "Dark frost"
        }
    }

    /// A stored value that is not one of the choices means the default.
    public static func resolve(_ raw: String) -> IslandBackground {
        IslandBackground(rawValue: raw) ?? .default
    }

    /// How black the fill behind the glass is. Only the two dark choices have one.
    public var fillOpacity: Double {
        switch self {
        case .darkFrost: 0.5
        case .darkGlass: 0.25
        case .glass, .frost: 0
        }
    }

    /// Clear glass, which never frosts, as against `.regular`, which always does.
    public var isClear: Bool {
        self == .glass || self == .darkGlass
    }

    /// The system's Liquid Glass slider, `NSGlassTintAmount` in the global domain, is 0 at
    /// Clear and 1 at Tinted. The glass tint follows it from 0.15 to 0.6. That mapping is
    /// ours, not Apple's, and it matches the folder panel's.
    public static func glassTint(systemAmount: Double) -> Double {
        0.15 + 0.45 * min(max(systemAmount, 0), 1)
    }
}
