import NotifyCore
import SwiftUI

enum IslandPalette {
    /// #3EFE6F
    static let accent = Color(
        .sRGB,
        red: 0x3E / 255.0,
        green: 0xFE / 255.0,
        blue: 0x6F / 255.0,
        opacity: 1
    )

    /// #D97757, the terracotta used for every category except a finished task.
    static let neutral = Color(
        .sRGB,
        red: 0xD9 / 255.0,
        green: 0x77 / 255.0,
        blue: 0x57 / 255.0,
        opacity: 1
    )

    /// #FF453A, used only for a control that throws the request away.
    static let danger = Color(
        .sRGB,
        red: 0xFF / 255.0,
        green: 0x45 / 255.0,
        blue: 0x3A / 255.0,
        opacity: 1
    )

    static func color(for category: EventCategory) -> Color {
        category == .taskComplete ? accent : neutral
    }
}
