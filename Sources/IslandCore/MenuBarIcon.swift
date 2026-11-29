import AppKit

public enum MenuBarIcon {
    /// Imperator red, the queue badge dot.
    static let badgeColor = NSColor(
        srgbRed: 0xA0 / 255.0,
        green: 0x18 / 255.0,
        blue: 0x18 / 255.0,
        alpha: 1
    )

    /// A capsule, the island itself, drawn as a template image so the menu bar
    /// tints it for light and dark. A filled Imperator red dot marks notifications
    /// still waiting behind the one on screen.
    public static func make(size: CGFloat = 18, badge: Bool = false) -> NSImage {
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

            if badge {
                let diameter = 5 * scale
                let dot = NSBezierPath(ovalIn: NSRect(
                    x: rect.width - diameter - 0.5,
                    y: rect.height - diameter - 0.5,
                    width: diameter,
                    height: diameter
                ))
                badgeColor.setFill()
                dot.fill()
            }

            return true
        }
        // With a badge the bitmap keeps its own colours. Without one it is a
        // template, which is what the menu bar expects.
        image.isTemplate = !badge
        return image
    }
}
