import AppKit
import Foundation

/// Geometry that depends on the text being shown. The controller measures the real
/// banner; every banner and every list row share one width.
public enum IslandLayout {
    private static let bodyFontSize: CGFloat = 12
    /// The app icon on a banner, and in a list row: the same size in both.
    public static let bannerIconSize: CGFloat = 32
    /// A rounded rectangle, not a capsule, like an iPhone banner.
    public static let bannerCorner: CGFloat = 20
    public static let bannerPadding: CGFloat = 12
    public static let bannerGap: CGFloat = 10
    /// Height of a banner with a headline and two lines under it.
    public static let bannerMaxHeight: CGFloat = 72

    /// One width for the single island and for every list row, so opening the list never
    /// changes how wide a banner is. Text is cut with an ellipsis instead of widening it.
    public static let bannerWidth: CGFloat = 356

    /// The list window: a row is a banner wide, with `listPadding` of air on each side.
    public static let listPadding: CGFloat = 12
    public static let listWidth: CGFloat = bannerWidth + 2 * listPadding

    // MARK: - Queue list

    /// One row of the queue list. Fixed, so every row is exactly as tall as its
    /// neighbour and the list height can be known before it is laid out.
    public static let queueRowHeight: CGFloat = 56
    /// Air between two notification capsules in the list.
    public static let rowSpacing: CGFloat = 6
    /// The line height of the 12 pt semibold Clear all label, in points.
    private static let clearAllLineHeight: CGFloat = 15
    /// The Clear all button's height: one 12 pt line of text with the banner padding above
    /// and below it.
    public static let clearAllButtonHeight: CGFloat = clearAllLineHeight + 2 * bannerPadding
    /// The Clear all button plus 6 pt of air under it, measured from the bottom of the list.
    /// Rows must be fully faded before this band starts, or they are read through the button.
    public static let clearAllBand: CGFloat = clearAllButtonHeight + 6
    /// Air between the last row and Clear all. Twice the gap between two rows: at the same gap the button read as another row.
    public static let clearAllGap: CGFloat = 12
    /// The rows the list shows at once unless the user chooses another number.
    public static let defaultVisibleRows = 8
    /// The numbers of rows Settings offers.
    public static let visibleRowChoices = [4, 6, 8, 10, 12]

    /// A stored number of rows that is not one of the choices falls back to the default.
    public static func clampVisibleRows(_ rows: Int) -> Int {
        visibleRowChoices.contains(rows) ? rows : defaultVisibleRows
    }

    /// The tallest the list gets for a number of rows: that many rows with their gaps, then
    /// the gap, Clear all and the air under it. At this height that many rows are whole at
    /// either end of the scroll.
    public static func maxListHeight(visibleRows rows: Int) -> CGFloat {
        let count = CGFloat(max(1, rows))
        return count * queueRowHeight + (count - 1) * rowSpacing + clearAllBand + clearAllGap
    }

    /// A list row has the banner's icon and corner, and its own paddings, which the text
    /// width and the opened row's height are worked out from.
    public static let rowIconSize: CGFloat = bannerIconSize
    public static let rowCorner: CGFloat = bannerCorner
    public static let rowHorizontalPadding: CGFloat = bannerPadding
    public static let rowVerticalPadding: CGFloat = 12
    public static let rowGap: CGFloat = bannerGap
    /// The gap between the headline and the text under it.
    public static let rowLineSpacing: CGFloat = 1
    /// The headline's line height, with a point to spare so the text never touches the
    /// row's edge.
    public static let rowTitleLineHeight: CGFloat = 17
    public static let rowTextInset: CGFloat = 2 * listPadding + 2 * rowHorizontalPadding + rowIconSize + rowGap
    /// Air under the list's last element, inside the window.
    public static let listBottomPadding: CGFloat = 12

    /// How tall a row is when its notification is opened in the list: one line of headline,
    /// then the text wrapped to at most `NotificationText.previewBodyLineLimit` lines. The
    /// number is measured, not guessed, so the window and the row can never disagree about
    /// how much room the text needs.
    public static func detailRowHeight(text: String, width: CGFloat) -> CGFloat {
        let bodyFont = NSFont.systemFont(ofSize: bodyFontSize)
        let lineHeight = ceil(bodyFont.ascender - bodyFont.descender + bodyFont.leading)
        let maxBody = lineHeight * CGFloat(NotificationText.previewBodyLineLimit)
        let rect = (text as NSString).boundingRect(
            with: NSSize(width: max(0, width), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: bodyFont]
        )
        let bodyHeight = min(maxBody, ceil(rect.height))
        let content = rowVerticalPadding + rowTitleLineHeight + rowLineSpacing + bodyHeight + rowVerticalPadding
        return max(queueRowHeight, ceil(content))
    }
}
