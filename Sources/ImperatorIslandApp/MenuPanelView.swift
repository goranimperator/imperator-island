import IslandCore
import SwiftUI

struct MenuPanelView: View {
    @Bindable var app: AppDelegate

    var body: some View {
        // No status band. The reader's state lives in Settings, with the explanation
        // and both access buttons. Repeating the sentence here only gave the menu a
        // second place to say the same thing.
        VStack(spacing: 0) {
            header
            Divider()
            actionsBand
            Divider()
            footer
        }
        .frame(width: MenuPanelMetrics.width)
        .background(Color.black.opacity(0.15))
        // Brandbook 7.7: a SwiftUI alert with Cancel and a destructive action. Both Clear
        // all buttons, here and in the island's list, end up asking this one question.
        .alert("Clear all notifications?", isPresented: $app.isConfirmingClearAll) {
            Button("Cancel", role: .cancel) { }
            Button("Clear all", role: .destructive) { app.clearAll() }
        } message: {
            Text(ClearAllCopy.warning)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: MenuBarIcon.make(size: 16))
                .renderingMode(.template)
                .foregroundStyle(.primary)
            Text(verbatim: AppIdentity.name)
                .font(.headline)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var actionsBand: some View {
        HStack(spacing: 8) {
            PanelButton(title: "Test notification") { app.testNotification() }
            PanelButton(title: app.clearState.buttonTitle) { app.askToClearAll() }
                .disabled(app.clearState == .clearing)
                .help(app.clearState.helpText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            LaunchAtLoginToggle()
            Spacer(minLength: 0)
            HoverButton(action: { app.openSettings() }) {
                HStack(spacing: 4) {
                    Image(systemName: "gear")
                    Text("Settings")
                }
                .font(.caption)
            }
            HoverButton(action: { AboutPanel.show() }) {
                Text("About").font(.caption)
            }
            .help("About \(AppIdentity.name)")
            HoverButton(action: { NSApp.terminate(nil) }) {
                Text("Quit").font(.caption)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

/// A real button surface: filled capsule, hairline border, brighter fill on hover.
/// Plain text with a hover fade reads as a label, not as something clickable.
private struct PanelButton: View {
    let title: String
    let action: () -> Void

    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    private let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(shape.fill(Color.primary.opacity(hovering && isEnabled ? 0.16 : 0.08)))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.55)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityAddTraits(.isButton)
    }
}
