import SwiftUI

/// A grey filled button in the Settings window: the unselected look of the choice buttons
/// (brandbook 3.2 and 7.20), 12pt semibold text on a quiet fill. The system's own button
/// draws its label in the tint, which is Imperator red here, and red text on a button
/// reads as a warning. No hover state; the fill darkens only while the button is pressed.
struct ActionButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
        .buttonStyle(SegmentStyle(selected: false))
    }
}
