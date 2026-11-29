import SwiftUI

enum AppColors {
    /// #A01818, Imperator red, used for on states such as the login switch.
    static let imperatorRed = Color(
        .sRGB,
        red: 0xA0 / 255.0,
        green: 0x18 / 255.0,
        blue: 0x18 / 255.0,
        opacity: 1
    )

    /// Terracotta, the same value the island uses for its accents.
    static let brand = Color(
        .sRGB,
        red: 0xD9 / 255.0,
        green: 0x77 / 255.0,
        blue: 0x57 / 255.0,
        opacity: 1
    )
}
