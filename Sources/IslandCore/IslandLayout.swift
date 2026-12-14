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
    /// The band at the bottom of the list where rows fade out instead of being cut.
    public static let listFadeHeight: CGFloat = 32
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
