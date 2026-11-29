import AppKit
import Foundation

/// Geometry that depends on the text being shown. The controller measures the real
/// pill offscreen; these values are the clamp and the fallback when a measurement
/// fails, so a probe can never leave the capsule narrower than its contents.
public enum IslandLayout {
    public static let collapsedMinWidth: CGFloat = 156
    /// Hard cap. Anything longer is cut with an ellipsis, so the capsule never grows
    /// past a corner of the screen whatever a sender puts in a notification.
    public static let collapsedMaxWidth: CGFloat = 300
    /// Below the collapsed cap on purpose: the preview is the island too, so it can
    /// never be wider than the cap, and a short pill would otherwise expand to more
    /// than its own limit.
    public static let expandedMinWidth: CGFloat = 280

    private static let titleFontSize: CGFloat = 12
    private static let bodyFontSize: CGFloat = 11
    /// Icon slot, the gap after it and the two horizontal paddings.
    private static let chrome: CGFloat = 50

    public static func clampWidth(_ width: CGFloat) -> CGFloat {
        min(collapsedMaxWidth, max(collapsedMinWidth, ceil(width)))
    }

    /// Title and summary are stacked, so the wider of the two sets the width. Adding
    /// both would reserve room for text that sits under the other line.
    public static func collapsedWidth(title: String, summary: String) -> CGFloat {
        let titleFont = NSFont.systemFont(ofSize: titleFontSize, weight: .semibold)
        let bodyFont = NSFont.systemFont(ofSize: bodyFontSize)
        let titleWidth = (NotificationText.clippedTitle(title) as NSString)
            .size(withAttributes: [.font: titleFont]).width
        let bodyWidth = (NotificationText.summary(summary) as NSString)
            .size(withAttributes: [.font: bodyFont]).width
        return clampWidth(max(titleWidth, bodyWidth) + chrome)
    }

    public static func expandedWidth(collapsedWidth: CGFloat) -> CGFloat {
        min(collapsedMaxWidth, max(expandedMinWidth, collapsedWidth + 16))
    }

    /// How tall the preview block may grow before it scrolls instead. Short text is
    /// drawn plain, so nothing is reserved for a scroll view that is not needed.
    public static let detailCapHeight: CGFloat = 180

    public static func detailTextHeight(_ text: String, width: CGFloat) -> CGFloat {
        guard width > 0, !text.isEmpty else { return 0 }
        let bounds = (text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: NSFont.systemFont(ofSize: bodyFontSize)]
        )
        return ceil(bounds.height)
    }
}
