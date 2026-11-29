import AppKit
import Foundation

/// Geometry that depends on the text being shown. Measuring here keeps the panel
/// width in step with what the label actually needs, so neither line truncates.
public enum IslandLayout {
    public static let collapsedMinWidth: CGFloat = 132
    public static let collapsedMaxWidth: CGFloat = 520
    public static let expandedMinWidth: CGFloat = 300

    private static let titleFontSize: CGFloat = 12
    private static let projectFontSize: CGFloat = 11
    private static let chrome: CGFloat = 64

    public static func collapsedWidth(title: String, projectName: String) -> CGFloat {
        let titleFont = NSFont.systemFont(ofSize: titleFontSize, weight: .semibold)
        let projectFont = NSFont.systemFont(ofSize: projectFontSize)
        let titleWidth = (title as NSString).size(withAttributes: [.font: titleFont]).width
        let projectWidth = (projectName as NSString).size(withAttributes: [.font: projectFont]).width
        let measured = ceil(titleWidth + projectWidth + chrome)
        return min(collapsedMaxWidth, max(collapsedMinWidth, measured))
    }

    public static func expandedWidth(collapsedWidth: CGFloat) -> CGFloat {
        max(expandedMinWidth, collapsedWidth + 16)
    }

    /// How tall the detail block may grow before it scrolls instead. Short text is
    /// drawn plain, so nothing is reserved for a scroll view that is not needed.
    public static let detailCapHeight: CGFloat = 180

    public static func detailTextHeight(_ text: String, width: CGFloat, monospaced: Bool) -> CGFloat {
        guard width > 0, !text.isEmpty else { return 0 }
        let font: NSFont = monospaced
            ? NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
            : NSFont.systemFont(ofSize: 11)
        let bounds = (text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        return ceil(bounds.height)
    }
}
