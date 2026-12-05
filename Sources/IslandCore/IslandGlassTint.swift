import Foundation

/// The tint the island puts on its glass. It lives in IslandCore so the contrast test can
/// hold the shipped value to the 4.5:1 rule instead of checking a copy of the number.
public enum IslandGlassTint {
    /// Kept from the first arithmetic pass. The screen showed it cannot carry the
    /// contrast alone, so `scrimOpacity` does that work and this only darkens the glass.
    public static let opacity: Double = 0.82

    /// The tint alone is not enough. Measured on screen, glass lifts a white backdrop to
    /// 0.578 luminance, so the tint is drawn over a dark bed inside the shape as well.
    /// This is the plan's stop rule: below 4.5:1 the pill is a dark surface that keeps
    /// the glass highlights.
    ///
    /// Measured on a white backdrop: 0.75 gave 0.032 luminance (12.8:1), far more than
    /// needed and effectively black glass, so 0.55 is the value that lands near the
    /// rule with the glass still visible.
    public static let scrimOpacity: Double = 0.55
}
