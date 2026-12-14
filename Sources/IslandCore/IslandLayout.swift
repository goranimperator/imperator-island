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

    /// Icon, gap and the two paddings of a list row, so the text width is known.
    public static let rowIconSize: CGFloat = 32
    public static let rowTextInset: CGFloat = 2 * listPadding + 2 * 12 + rowIconSize + 10
    public static let rowCorner: CGFloat = 20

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
        return max(queueRowHeight, ceil(12 + 16 + 2 + bodyHeight + 12))
    }

}
