import XCTest
@testable import NotifyCore

final class IconTests: XCTestCase {
    func testMenuBarIconStaysWhiteAndUntinted() throws {
        let image = MenuBarIcon.make()
        XCTAssertEqual(image.size.width, 18)
        XCTAssertEqual(image.size.height, 18)
        XCTAssertFalse(image.isTemplate, "the glyph is drawn white and must not be recoloured")
        XCTAssertNotNil(image.tiffRepresentation)

        let rep = try render(image)
        var opaque = 0
        for x in 0..<18 {
            for y in 0..<18 {
                guard let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.9 else { continue }
                opaque += 1
                XCTAssertGreaterThan(color.redComponent, 0.9, "pixel \(x),\(y) is not white")
                XCTAssertGreaterThan(color.greenComponent, 0.9, "pixel \(x),\(y) is not white")
                XCTAssertGreaterThan(color.blueComponent, 0.9, "pixel \(x),\(y) is not white")
            }
        }
        // A hairline outline on an 18 pt canvas only has a dozen fully opaque pixels.
        XCTAssertGreaterThan(opaque, 8, "the glyph drew nothing")
    }

    func testBadgeDrawsImperatorRedDot() throws {
        let rep = try render(MenuBarIcon.make(badge: true))
        var red = 0
        for x in 0..<18 {
            for y in 0..<18 {
                guard let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.9 else { continue }
                let closeToBadge = abs(color.redComponent - 0xA0 / 255.0) < 0.05
                    && abs(color.greenComponent - 0x18 / 255.0) < 0.05
                    && abs(color.blueComponent - 0x18 / 255.0) < 0.05
                if closeToBadge { red += 1 }
            }
        }
        XCTAssertGreaterThan(red, 4, "no #A01818 dot was drawn")
    }

    private func render(_ image: NSImage, size: CGFloat = 18) throws -> NSBitmapImageRep {
        let pixels = Int(size)
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixels,
            pixelsHigh: pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
}
