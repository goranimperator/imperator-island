import SwiftUI

/// A button in a settings page: neutral text on a quiet filled surface, brighter under the
/// pointer. The system's own button draws its label in the tint, which is Imperator red
/// here, and red text on a button reads as a warning.
struct ActionButton: View {
    let title: String
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white.opacity(hovering ? 0.16 : 0.08))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(HoverFade.animation, value: hovering)
    }
}
