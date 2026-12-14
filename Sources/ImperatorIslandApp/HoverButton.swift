import SwiftUI

/// How hovering is shown on a quiet control: dimmed until the pointer is over it, then
/// whole. One animation for every control that does it.
enum HoverFade {
    static let dimmedOpacity: Double = 0.45
    static let animation = Animation.easeOut(duration: 0.12)
}

private struct HoverFadeModifier: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .opacity(hovering ? 1.0 : HoverFade.dimmedOpacity)
            .onHover { hovering = $0 }
            .animation(HoverFade.animation, value: hovering)
    }
}

extension View {
    /// Dimmed at rest and whole under the pointer.
    func hoverFade() -> some View {
        modifier(HoverFadeModifier())
    }
}

struct HoverButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverFade()
        .accessibilityAddTraits(.isButton)
    }
}
