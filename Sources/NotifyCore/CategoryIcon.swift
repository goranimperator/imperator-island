import AppKit

/// Lucide glyphs for the two categories that need one, drawn on the same 24 unit
/// grid and stroke weight as the menu bar icon. Categories without a glyph keep
/// their SF Symbol, so `image(for:size:)` returning nil means "use symbolName".
public enum CategoryIcon {
    public static func image(for category: EventCategory, size: CGFloat) -> NSImage? {
        switch category {
        case .question: return render(size: size, draw: drawCircleQuestion)
        case .permissionRequest: return render(size: size, draw: drawShieldExclamation)
        case .taskComplete, .error, .generic: return nil
        }
    }

    private static func render(size: CGFloat, draw: @escaping (CGFloat) -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            draw(rect.width / 24.0)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// SVG coordinates are y down, AppKit is y up.
    private static func point(_ x: CGFloat, _ y: CGFloat, _ scale: CGFloat) -> NSPoint {
        NSPoint(x: x * scale, y: (24 - y) * scale)
    }

    private static func stroked(_ scale: CGFloat, width: CGFloat = 2) -> NSBezierPath {
        let path = NSBezierPath()
        path.lineWidth = width * scale
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        NSColor.black.setStroke()
        return path
    }

    /// lucide circle-question-mark
    private static func drawCircleQuestion(_ scale: CGFloat) {
        let circle = stroked(scale)
        let inset = circle.lineWidth / 2
        circle.appendOval(in: NSRect(
            x: 2 * scale + inset,
            y: 2 * scale + inset,
            width: 20 * scale - inset * 2,
            height: 20 * scale - inset * 2
        ))
        circle.stroke()

        let mark = stroked(scale)
        mark.move(to: point(9, 9.5, scale))
        mark.curve(
            to: point(15, 9.5, scale),
            controlPoint1: point(9, 6.0, scale),
            controlPoint2: point(15, 6.0, scale)
        )
        mark.curve(
            to: point(12, 13, scale),
            controlPoint1: point(15, 11.6, scale),
            controlPoint2: point(13.2, 11.6, scale)
        )
        mark.stroke()

        let dot = stroked(scale)
        dot.move(to: point(12, 17, scale))
        dot.line(to: point(12, 17.01, scale))
        dot.stroke()
    }

    /// lucide shield-exclamation-point
    private static func drawShieldExclamation(_ scale: CGFloat) {
        let shield = stroked(scale)
        shield.move(to: point(20, 13, scale))
        shield.curve(to: point(12, 22, scale), controlPoint1: point(20, 19.4, scale), controlPoint2: point(15.8, 21.8, scale))
        shield.curve(to: point(4, 13, scale), controlPoint1: point(8.2, 21.8, scale), controlPoint2: point(4, 19.4, scale))
        shield.line(to: point(4, 6, scale))
        shield.curve(to: point(5, 5, scale), controlPoint1: point(4, 5.5, scale), controlPoint2: point(4.5, 5, scale))
        shield.curve(to: point(12, 2.4, scale), controlPoint1: point(7.2, 5, scale), controlPoint2: point(9.6, 3.4, scale))
        shield.curve(to: point(19, 5, scale), controlPoint1: point(14.4, 3.4, scale), controlPoint2: point(16.8, 5, scale))
        shield.curve(to: point(20, 6, scale), controlPoint1: point(19.5, 5, scale), controlPoint2: point(20, 5.5, scale))
        shield.close()
        shield.stroke()

        let bar = stroked(scale)
        bar.move(to: point(12, 8, scale))
        bar.line(to: point(12, 12, scale))
        bar.stroke()

        let dot = stroked(scale)
        dot.move(to: point(12, 16, scale))
        dot.line(to: point(12, 16.01, scale))
        dot.stroke()
    }
}
