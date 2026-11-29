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

    @Test("The badge keeps its Imperator red dot")
    func badgeKeepsItsImperatorRedDot() throws {
        let image = MenuBarIcon.make(badge: true)
        #expect(!image.isTemplate, "a coloured badge must not be recoloured")
        let rep = try render(image)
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
        #expect(red > 4, "no #A01818 dot was drawn")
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
