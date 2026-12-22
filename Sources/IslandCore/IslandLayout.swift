import CoreGraphics

/// Geometry that depends on the text being shown. The controller measures the real
/// banner; every banner and every list row share one width.
public enum IslandLayout {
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
    /// From the top of one row to the top of the next.
    public static let rowPitch: CGFloat = queueRowHeight + rowSpacing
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

    /// The row a point is on, counted from the top of the first one. Nil between two rows and
    /// past the last.
    public static func rowIndex(at y: CGFloat, count: Int) -> Int? {
        guard y >= 0, y < CGFloat(count) * rowPitch else { return nil }
        let index = Int(y / rowPitch)
        return y - CGFloat(index) * rowPitch < queueRowHeight ? index : nil
    }

    /// Whether the view has got to a row, or to the place under it, from the row's top edge
    /// counted from the top of the view. A row above the view counts too: a long scroll can
    /// jump past one, and VoiceOver would miss it.
    public static func isReached(rowTop: CGFloat, viewHeight: CGFloat) -> Bool {
        rowTop < viewHeight + rowPitch
    }

    /// A list row has the banner's icon and corner, and its own paddings.
    public static let rowIconSize: CGFloat = bannerIconSize
    public static let rowCorner: CGFloat = bannerCorner
    public static let rowHorizontalPadding: CGFloat = bannerPadding
    public static let rowVerticalPadding: CGFloat = 12
    public static let rowGap: CGFloat = bannerGap
    /// The gap between the headline and the text under it.
    public static let rowLineSpacing: CGFloat = 1
    /// The Clear pill that a swipe left brings out beside a row, and the gap between them.
    public static let rowClearWidth: CGFloat = 84
    public static let rowSwipeGap: CGFloat = 6
    /// How far a row has moved when its Clear pill sits open: the gap and the pill.
    public static let rowSwipeReveal: CGFloat = rowClearWidth + rowSwipeGap
    /// Air under the list's last element, inside the window.
    public static let listBottomPadding: CGFloat = 12
}
