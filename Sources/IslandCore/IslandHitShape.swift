import CoreGraphics

/// The visible form of the island, as geometry. The panel is a rectangle, the island
/// is a capsule or a rounded rectangle, and everything outside the form must behave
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
    /// The list's corner radius. The view draws with this same value, so what takes
    /// clicks and what is drawn are the same rectangle.
    public static let listCornerRadius: CGFloat = 26

    public static func contains(
        point: CGPoint,
        in frame: CGRect,
        expanded: Bool,
        margin: CGFloat = margin
    ) -> Bool {
        guard frame.width > 0, frame.height > 0 else { return false }
        let inflated = frame.insetBy(dx: -margin, dy: -margin)
        guard inflated.contains(point) else { return false }
        return expanded ? roundedRectangleContains(point, frame: inflated) : capsuleContains(point, frame: inflated)
    }

    /// Union of both forms, for the moment the island is a pill growing into a list and
    /// neither shape holds the whole thing.
    public static func containsDuringMorph(
        point: CGPoint,
        in frame: CGRect,
        margin: CGFloat = margin
    ) -> Bool {
        contains(point: point, in: frame, expanded: false, margin: margin)
            || contains(point: point, in: frame, expanded: true, margin: margin)
    }

    /// Capsule: a rectangle with two half circles at the ends. The ends are circles
    /// centred one radius in from each side, not a corner radius.
    private static func capsuleContains(_ point: CGPoint, frame: CGRect) -> Bool {
        let radius = min(frame.height, frame.width) / 2
        let left = CGPoint(x: frame.minX + radius, y: frame.midY)
        let right = CGPoint(x: frame.maxX - radius, y: frame.midY)
        if point.x >= left.x, point.x <= right.x {
            return abs(point.y - frame.midY) <= radius
        }
        let centre = point.x < left.x ? left : right
        return hypot(point.x - centre.x, point.y - centre.y) <= radius
    }

    private static func roundedRectangleContains(_ point: CGPoint, frame: CGRect) -> Bool {
        let radius = min(listCornerRadius, min(frame.width, frame.height) / 2)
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
