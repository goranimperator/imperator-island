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

    // MARK: - Queue list

    /// One row of the queue list. Fixed, so every row is exactly as tall as its
    /// neighbour and the list height can be known before it is laid out.
    public static let queueRowHeight: CGFloat = 40
    /// Air between two notification capsules in the list.
    public static let rowSpacing: CGFloat = 6
    /// The band at the bottom of the list where rows fade out instead of being cut.
    public static let listFadeHeight: CGFloat = 32
    /// How far the blurred ground behind the list takes to fade out at its left and
    /// right edges, and at its bottom edge, in points.
    public static let backdropSideFade: CGFloat = 36
    /// The fade at the top, where the blur meets the menu bar. It ends where the first row
    /// starts, so the blur is already gone by the time it would be cut off by the bar.
    public static let backdropTopFade: CGFloat = 17
    /// Corner radius of the blurred ground. Large, so the blur reads as a soft oval around
    /// the pills and not as a rectangle with feathered edges.
    public static let backdropCorner: CGFloat = 70
    /// How much black sits over the blur, 0 to 1. Higher is more opaque.
    public static let backdropVeil: Double = 0
    public static let backdropBottomFade: CGFloat = 56
    /// The band at the top, where a row sliding out is softened toward the menu bar.
    /// Short on purpose: the first row starts right at the top, so a full band would dim
    /// it whenever the list sits at its top.
    public static let listTopFadeHeight: CGFloat = 12
    /// The Clear all button's own height plus the air under it, measured from the bottom
    /// of the list. Rows must be fully faded before this band starts, or they are read
    /// through the button.
    public static let clearAllBand: CGFloat = 31
    /// Room under the last row in the scroll content: the fade plus the button's band, so
    /// the last row can come fully clear of both at the end of the scroll.
    public static let listBottomInset: CGFloat = clearAllBand + listFadeHeight
    /// Everything the list draws besides its rows: padding, the gap and the Clear all
    /// button. Only used to size the window before the list has ever been measured.
    public static let listChromeHeight: CGFloat = 64
    /// One line of text when the list has nothing to show. The gesture still opens the
    /// island, so it has to be tall enough to say so.
    public static let emptyListHeight: CGFloat = 44
    /// Everything the list draws under the rows: the short top fade, the bottom fade and
    /// the band the Clear all button floats over. The list is sized as rows plus this,
    /// or the first rows sit inside the fades and read as ghosts.
    public static let listBandHeight: CGFloat = listTopFadeHeight + listFadeHeight + clearAllBand

    /// The list is as tall as its rows, up to half the screen it sits on.
    public static func listHeight(rowCount: Int, maxHeight: CGFloat) -> CGFloat {
        let content = CGFloat(max(rowCount, 1)) * queueRowHeight
        return min(max(0, maxHeight), content)
    }

    /// How tall a row is when its notification is opened in the list: one line of title,
    /// then the body wrapped to at most four lines. The number is measured, not guessed,
    /// so the window and the row can never disagree about how much room the text needs.
    public static func detailRowHeight(title: String, body: String, width: CGFloat) -> CGFloat {
        let bodyFont = NSFont.systemFont(ofSize: bodyFontSize)
        let lineHeight = ceil(bodyFont.ascender - bodyFont.descender + bodyFont.leading)
        let maxBody = lineHeight * 4
        let rect = (body as NSString).boundingRect(
            with: NSSize(width: max(0, width), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: bodyFont]
        )
        let bodyHeight = min(maxBody, ceil(rect.height))
        return max(queueRowHeight, ceil(15 + 2 + bodyHeight + 12))
    }

}
