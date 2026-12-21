import AppKit

/// Drawn rather than an SF Symbol: this is the app's own mark, in the menu bar and the
/// panel header, and it has to read as this app at a glance (brandbook 8.1). The nearest
/// symbol, `capsule`, would make it look like a plain shape (D-88, Goran 2026-12-21).
public enum MenuBarIcon {
    /// The brandbook badge: an 8 pt dot in badge red, bottom right of the status item.
    public static let badgeDiameter: CGFloat = 8

    /// Badge red, `#D93333`. The Imperator red `#A01818` is the brand colour; the badge
    /// is the brighter one every app in the family uses, so it reads on a dark menu bar.
    public static let badgeColor = NSColor(
        srgbRed: 0xD9 / 255.0,
        green: 0x33 / 255.0,
        blue: 0x33 / 255.0,
        alpha: 1
    )

    /// Where the badge dot sits inside a status item button. The button is flipped, its
    /// origin at the top left, so the corner with the largest y is the bottom right.
    public static func badgeRect(in bounds: NSRect) -> NSRect {
        NSRect(
            x: bounds.maxX - badgeDiameter,
            y: bounds.maxY - badgeDiameter,
            width: badgeDiameter,
            height: badgeDiameter
        )
    }

    /// A capsule, the island itself, drawn as a template image so the menu bar tints it
    /// for light and dark. Always a template: the badge is a view on top of the button,
    /// so it keeps its colour without turning the glyph into a bitmap with a fixed
    /// colour, which is black and vanishes on a dark menu bar.
    public static func make(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let scale = rect.width / 24.0
            let stroke = max(1.4, 1.8 * scale)

            NSColor.black.setStroke()

            let capsule = NSBezierPath(
                roundedRect: NSRect(x: 2 * scale, y: 8.5 * scale, width: 20 * scale, height: 7 * scale),
                xRadius: 3.5 * scale,
                yRadius: 3.5 * scale
            )
            capsule.lineWidth = stroke
            capsule.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
