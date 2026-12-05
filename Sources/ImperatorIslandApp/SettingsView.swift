import IslandCore
import Observation
import SwiftUI

struct SettingsView: View {
    let app: AppDelegate
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        TabView {
            Tab("General", systemImage: "slider.horizontal.3") {
                general
            }
            Tab("Apps", systemImage: "square.grid.2x2") {
                AppPickerView(app: app)
            }
        }
        .frame(width: 560, height: 620)
    }

    private var general: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section("Display") {
                    HStack(spacing: 10) {
                        Text("Keep on screen")
                            .font(.system(size: 13))
                        Spacer(minLength: 0)
                        Picker("Keep on screen", selection: $settings.displaySeconds) {
                            ForEach(Array(AppSettings.allowedSeconds), id: \.self) { seconds in
                                Text("\(seconds)s").tag(seconds)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 220)
                        // The number rolls to its new value instead of swapping, so a
                        // change reads as a change and not as a redraw.
                        Text(verbatim: "\(settings.displaySeconds) s")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .contentTransition(.numericText())
                            .animation(.snappy, value: settings.displaySeconds)
                            .frame(width: 34, alignment: .trailing)
                    }
                    Text("The island collapses on its own after this many seconds. A preview opened with a swipe down stays until you close it.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        Text("Open at Login")
                            .font(.system(size: 13))
                        Spacer(minLength: 0)
                        LaunchAtLoginToggle()
                    }
                }

                section("Access") {
                    HStack(spacing: 8) {
                        Image(systemName: app.state.isReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(app.state.isReady ? Color.green : Color.orange)
                        Text(verbatim: app.state.sentence)
                            .font(.system(size: 12, weight: .medium))
                        Spacer(minLength: 0)
                    }

                    Text("macOS keeps every delivered notification in a store that only an app with Full Disk Access can read. Grant it once, then come back here.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack {
                        Button("Open Full Disk Access settings") { app.openFullDiskAccess() }
                        Button("Check again") { app.checkAccessAgain() }
                    }
                }

                section("Native banners") {
                    Text("To keep the island as the only place a notification appears, open Notifications in System Settings, pick each app, and switch off Desktop. Leave Allow notifications and Notification Center on: with them off macOS never delivers the notification, so nothing is left for the island to read.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Notifications settings") { app.openNotificationSettings() }
                }

                section("Try it") {
                    HStack {
                        Button("Test notification") { app.testNotification() }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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
}

struct LaunchAtLoginToggle: View {
    @State private var isEnabled = LaunchAtLogin.isEnabled

    var body: some View {
        Toggle("", isOn: $isEnabled)
            .toggleStyle(.switch)
            .scaleEffect(0.55, anchor: .trailing)
            .tint(AppColors.brand)
            .labelsHidden()
            .onChange(of: isEnabled) { _, newValue in
                LaunchAtLogin.set(newValue)
                isEnabled = LaunchAtLogin.isEnabled
            }
    }
}
