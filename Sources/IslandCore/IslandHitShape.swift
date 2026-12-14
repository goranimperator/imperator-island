import CoreGraphics
import Foundation

/// The visible form of the island, as geometry. The panel is a rectangle, the island
/// is a rounded rectangle (a banner, or the rows of the list), and everything outside the form must behave
/// like empty desktop: clicks go to the app behind and nothing lights up under the
/// pointer.
///
/// Two different margins are in play and they answer different questions. Pass through
/// uses the exact shape: one point outside the visible edge belongs to the app behind.
/// Hit testing, which only runs when a click already landed on the panel, allows a
/// small margin so the edge itself is not a set of dead pixels.
public enum IslandHitShape {
    /// How far outside the visible edge a click still counts as on the island, once the
    /// click has reached the panel at all.
    public static let margin: CGFloat = 8

    /// `frame` is the panel's, and `flipped` says whether its y axis grows downwards (a
    /// hosted view's does, the panel's own frame does not).
    public static func contains(
        point: CGPoint,
        in frame: CGRect,
        expanded: Bool,
        margin: CGFloat = margin,
        flipped: Bool = false
    ) -> Bool {
        guard frame.width > 0, frame.height > 0 else { return false }
        let form = expanded ? listForm(of: frame, flipped: flipped) : frame
        let inflated = form.insetBy(dx: -margin, dy: -margin)
        guard inflated.contains(point) else { return false }
        let corner = expanded ? IslandLayout.rowCorner : IslandLayout.bannerCorner
        return roundedRectangleContains(point, frame: inflated, cornerRadius: corner + margin)
    }

    /// The part of the open list's window that is drawn: as wide as the rows, without the
    /// air under the last element. The side gutters and that air belong to the app behind.
    public static func listForm(of frame: CGRect, flipped: Bool) -> CGRect {
        var form = frame.insetBy(dx: IslandLayout.listPadding, dy: 0)
        form.size.height = max(0, form.height - IslandLayout.listBottomPadding)
        if !flipped { form.origin.y += IslandLayout.listBottomPadding }
        return form
    }

    private static func roundedRectangleContains(
        _ point: CGPoint,
        frame: CGRect,
        cornerRadius: CGFloat
    ) -> Bool {
        let radius = min(cornerRadius, min(frame.width, frame.height) / 2)
        // The cross in the middle, then the four corner circles.
        let horizontal = CGRect(
            x: frame.minX,
            y: frame.minY + radius,
            width: frame.width,
            height: frame.height - 2 * radius
        )
        if horizontal.contains(point) { return true }
        let vertical = CGRect(
            x: frame.minX + radius,
            y: frame.minY,
            width: frame.width - 2 * radius,
            height: frame.height
        )
        if vertical.contains(point) { return true }
        let corners = [
            CGPoint(x: frame.minX + radius, y: frame.minY + radius),
            CGPoint(x: frame.maxX - radius, y: frame.minY + radius),
            CGPoint(x: frame.minX + radius, y: frame.maxY - radius),
            CGPoint(x: frame.maxX - radius, y: frame.maxY - radius)
        ]
        return corners.contains { hypot(point.x - $0.x, point.y - $0.y) <= radius }
    }
}
