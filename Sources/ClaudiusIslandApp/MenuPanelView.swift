import SwiftUI
import NotifyCore

struct MenuPanelView: View {
    @ObservedObject var app: AppDelegate
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            receiverBand
            Divider()
            eventsBand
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
            Text(verbatim: "Claudius Island")
                .font(.headline)
            Spacer(minLength: 0)
            HoverButton(action: { app.clearQueue() }) {
                Text("Clear").font(.caption)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var receiverBand: some View {
        HStack(spacing: 10) {
            Image(systemName: app.statusIsError ? "exclamationmark.triangle.fill" : "antenna.radiowaves.left.and.right")
                .font(.system(size: 16))
                .foregroundStyle(app.statusIsError ? AppColors.brand : Color.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: app.statusText)
                    .font(.system(size: 12, weight: .medium))
                Text(verbatim: "127.0.0.1:\(String(app.port)) · \(app.interactive ? "answerable" : "read only")")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HoverButton(action: { app.startReceiver() }) {
                Text("Restart").font(.caption)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var eventsBand: some View {
        VStack(alignment: .leading, spacing: 8) {
            if app.events.isEmpty {
                Text("No events yet. Use Test to check the island.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(app.events.prefix(3)) { event in
                    HStack(spacing: 10) {
                        CategoryGlyph(category: event.category, size: 13)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: event.title)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Text(verbatim: "\(event.category.displayName) · \(event.projectName)")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actionsBand: some View {
        HStack(spacing: 8) {
            testButton("Test request") { app.sendTestEvent() }
            testButton("Test question") { app.sendTestQuestion() }
            testButton("Test complete") { app.sendTestComplete() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// Three equal thirds of the band, so no label pushes the others around.
    private func testButton(_ title: String, action: @escaping () -> Void) -> some View {
        PanelButton(title: title, action: action)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Text("Open at Login")
                .font(.caption)
            Toggle("", isOn: $launchAtLogin)
                .toggleStyle(.switch)
                .tint(AppColors.imperatorRed)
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
