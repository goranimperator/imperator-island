import AppKit
import Testing
@testable import IslandCore

@Suite("Menu bar icon")
@MainActor
struct IconTests {

    @Test("The glyph is a template image")
    func menuBarIconIsATemplateGlyph() {
        let image = MenuBarIcon.make()
        #expect(image.size.width == 18)
        #expect(image.size.height == 18)
        #expect(image.isTemplate, "the menu bar tints the glyph, so it must be a template")
        #expect(image.tiffRepresentation != nil)
    }

    @Test("The capsule draws pixels")
    func glyphDrawsPixels() throws {
        let rep = try render(MenuBarIcon.make())
        var opaque = 0
        for x in 0..<18 {
            for y in 0..<18 {
                guard let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.5 else { continue }
                opaque += 1
            }
        }
        #expect(opaque > 8, "the capsule drew nothing")
    }

    @Test("The badge is the brandbook dot: 8 pt, badge red")
    func badgeIsTheBrandbookDot() throws {
        #expect(MenuBarIcon.badgeDiameter == 8)
        let color = try #require(MenuBarIcon.badgeColor.usingColorSpace(.sRGB))
        #expect(abs(color.redComponent - 0xD9 / 255.0) < 0.001)
        #expect(abs(color.greenComponent - 0x33 / 255.0) < 0.001)
        #expect(abs(color.blueComponent - 0x33 / 255.0) < 0.001)
    }

    @Test("The dot sits in the bottom right corner of a flipped status button")
    func badgeSitsBottomRight() {
        let square = MenuBarIcon.badgeRect(in: NSRect(x: 0, y: 0, width: 22, height: 22))
        #expect(square == NSRect(x: 14, y: 14, width: 8, height: 8))
        let wide = MenuBarIcon.badgeRect(in: NSRect(x: 0, y: 0, width: 30, height: 22))
        #expect(wide.maxX == 30 && wide.maxY == 22, "pinned to the corner whatever the width")
    }

    private func render(_ image: NSImage, size: CGFloat = 18) throws -> NSBitmapImageRep {
        let pixels = Int(size)
        let rep = try #require(NSBitmapImageRep(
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
