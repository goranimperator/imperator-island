import SwiftUI
import NotifyCore

struct SettingsView: View {
    @ObservedObject var app: AppDelegate
    @State private var copied: String?
    @State private var installed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section("Receiver") {
                    LabeledContent("Status") {
                        Text(verbatim: app.statusText)
                            .foregroundStyle(app.statusIsError ? Color.orange : Color.secondary)
                    }
                    LabeledContent("Port") {
                        TextField("47600", value: $app.port, format: .number)
                            .frame(width: 80)
                            .onSubmit { app.startReceiver() }
                    }
                    Toggle("Answer permission requests from the island", isOn: $app.interactive)
                        .onChange(of: app.interactive) { _, _ in app.startReceiver() }
                    LabeledContent("Notifications") {
                        Text(verbatim: app.notificationsAllowed ? "Allowed" : "Denied. Enable in System Settings, Notifications.")
                            .foregroundStyle(.secondary)
                    }
                }

                section("Token") {
                    Text(verbatim: app.token)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    HStack {
                        Button("Copy token") { copy(app.token, label: "token") }
                        Button("Rotate") { app.rotateToken() }
                    }
                    Text("The token never goes into settings.json. The hook script reads it from the app support folder.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                section("Hooks") {
                    Text("1. Save the script, 2. paste the JSON into ~/.claude/settings.json, 3. restart the session.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    HStack {
                        Button(installed ? "Script saved" : "Save hook script") {
                            app.writeHookScript()
                            installed = true
                        }
                        Button("Copy hook JSON") { copy(app.hookJSON, label: "hook JSON") }
                    }
                    Text(verbatim: app.hookScript)
                        .font(.system(size: 10, design: .monospaced))
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                        .textSelection(.enabled)
                    Text(verbatim: app.hookJSON)
                        .font(.system(size: 10, design: .monospaced))
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                        .textSelection(.enabled)
                }

                section("Try it") {
                    HStack {
                        Button("Test permission request") { app.sendTestEvent() }
                        Button("Test question") { app.sendTestQuestion() }
                    }
                }

                if let copied {
                    Text(verbatim: "Copied \(copied)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
        .frame(width: 560, height: 560)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: title.uppercased())
                .font(.system(size: 10, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func copy(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = label
    }
}
