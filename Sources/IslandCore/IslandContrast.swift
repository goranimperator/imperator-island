import Foundation

/// Contrast for white text on the island's glass, from measurements on screen.
///
/// Glass is translucent, so the backdrop decides the contrast, and the worst case is a
/// pure white page. The first model here was arithmetic and it was wrong: it predicted a
/// dark tint would carry white text, and the screen showed the glass lifting a white
/// backdrop far brighter than the formula said. What remains is the model fitted to the
/// screenshots, and the rule that keeps the saved values honest.
public enum IslandContrast {
    public static let whiteText = 1.0
    public static let minimumRatio = 4.5

    /// WCAG relative luminance of white text over a background of that luminance.
    public static func ratio(background: Double) -> Double {
        let lighter = max(whiteText, background)
        let darker = min(whiteText, background)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// What a white backdrop measured through the glass with no dark bed under it. The
    /// arithmetic said 0.148; the screen said 0.578.
    public static let measuredLiftOnWhite = 0.578

    /// The lift falls off as the dark bed gets denser. The exponent fits two measured
    /// points: no bed 0.578, a 0.75 bed 0.032.
    public static let scrimFalloff = 2.09

    /// Effective background with a black bed of `scrim` under the glass.
    public static func measuredBackground(backdrop: Double, scrim: Double) -> Double {
        let lift = measuredLiftOnWhite * pow(1 - max(0, min(1, scrim)), scrimFalloff)
        return lift * max(0, min(1, backdrop))
    }

    /// True when the shipped bed keeps white text at 4.5:1 on the worst backdrop.
    public static func passesWithScrim(_ scrim: Double) -> Bool {
        ratio(background: measuredBackground(backdrop: 1, scrim: scrim)) >= minimumRatio
    }
}
