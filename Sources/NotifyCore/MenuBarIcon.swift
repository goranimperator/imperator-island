import AppKit

public enum MenuBarIcon {
    /// Imperator red, the queue badge dot.
    static let badgeColor = NSColor(
        srgbRed: 0xA0 / 255.0,
        green: 0x18 / 255.0,
        blue: 0x18 / 255.0,
        alpha: 1
    )

    /// The usb-c port outline on its own, drawn white, with an Imperator red dot in
    /// the top right corner when something is waiting. The status item shows the
    /// bitmap as is instead of a template, so neither colour is ever recoloured by
    /// the system.
    public static func make(size: CGFloat = 18, badge: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let scale = rect.width / 24.0
            let stroke = max(1.4, 1.8 * scale)

            NSColor.white.setStroke()

            let body = NSBezierPath(
                roundedRect: NSRect(x: 2 * scale, y: 8 * scale, width: 20 * scale, height: 8 * scale),
                xRadius: 4 * scale,
                yRadius: 4 * scale
            )
            body.lineWidth = stroke
            body.stroke()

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
        image.isTemplate = false
        return image
    }
}
