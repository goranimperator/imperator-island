import IslandCore
import SwiftUI

struct MenuPanelView: View {
    let app: AppDelegate
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            stateBand
            Divider()
            actionsBand
            Divider()
            footer
        }
        .frame(width: MenuPanelMetrics.width)
        .background(Color.black.opacity(0.15))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: MenuBarIcon.make(size: 16))
                .renderingMode(.template)
                .foregroundStyle(.primary)
            Text(verbatim: "Imperator Island")
                .font(.headline)
            Spacer(minLength: 0)
            HoverButton(action: { app.clearAll() }) {
                Text("Clear all").font(.caption)
            }
            .help(ClearAllCopy.warning)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var stateBand: some View {
        HStack(spacing: 10) {
            Image(systemName: app.state.isReady ? "bell.badge" : "exclamationmark.triangle.fill")
                .font(.system(size: 16))
                .foregroundStyle(app.state.isReady ? Color.secondary : Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: app.state.sentence)
                    .font(.system(size: 12, weight: .medium))
                Text(verbatim: "All notifications, one island")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HoverButton(action: { app.checkAccessAgain() }) {
                Text("Check").font(.caption)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var actionsBand: some View {
        HStack(spacing: 8) {
            PanelButton(title: "Test notification") { app.testNotification() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Text("Open at Login")
                .font(.caption)
            Toggle("", isOn: $launchAtLogin)
                .toggleStyle(.switch)
                .tint(AppColors.brand)
                .scaleEffect(0.55, anchor: .trailing)
                .labelsHidden()
                .onChange(of: launchAtLogin) { _, newValue in
                    LaunchAtLogin.set(newValue)
                    launchAtLogin = LaunchAtLogin.isEnabled
                }
            Spacer(minLength: 0)
            HoverButton(action: { app.openSettings() }) {
                HStack(spacing: 4) {
                    Image(systemName: "gear")
                    Text("Settings")
                }
                .font(.caption)
            }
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

    private let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(shape.fill(Color.primary.opacity(hovering ? 0.16 : 0.08)))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityAddTraits(.isButton)
    }
}
