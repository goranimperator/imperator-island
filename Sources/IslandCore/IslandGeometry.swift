import CoreGraphics
import Foundation

/// The window math for the morph: the panel is given room for both states before the
/// content starts moving, and snapped to the state it ended in once the animation is
/// done. Nothing here resizes the window per frame.
public enum IslandGeometry {
    /// How long the content animation may take before the window is allowed to shrink
    /// back to it. The value in Sanningens siffror.
    public static let snapDelay: TimeInterval = 0.30

    /// The frame the panel needs while it changes shape: room for the wider and the
    /// taller of the two states. The content moves inside it, so the window itself never
    /// has to follow a spring.
    public static func unionSize(collapsed: CGSize, expanded: CGSize) -> CGSize {
        CGSize(
            width: max(collapsed.width, expanded.width),
            height: max(collapsed.height, expanded.height)
        )
    }

    /// The frame the panel takes once the morph is over.
    public static func settledSize(collapsed: CGSize, expanded: CGSize, expandedNow: Bool) -> CGSize {
        expandedNow ? expanded : collapsed
    }

    /// Whether the panel is roomy enough for the content it is showing. The debug
    /// assertion in 5.3 is this question, asked once per frame.
    public static func holds(content: CGSize, in panel: CGSize, tolerance: CGFloat = 0.5) -> Bool {
        content.width <= panel.width + tolerance && content.height <= panel.height + tolerance
    }
}
