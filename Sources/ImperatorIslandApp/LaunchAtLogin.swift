import IslandCore
import ServiceManagement
import SwiftUI
import os

enum LaunchAtLogin {
    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "login")

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
            // A self-signed app is registered but waits for the user's approval in System
            // Settings, Login Items. Without a pointer there the switch just snaps back.
            if enabled, SMAppService.mainApp.status == .requiresApproval {
                logger.notice("open at login needs approval in Login Items")
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch {
            // Registration can fail for a moved bundle. The toggle reflects the real
            // status afterwards, so the UI corrects itself; the log says why.
            logger.error("open at login failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Brandbook 7.2: the label and the switch, dimmed until hovered. The menu footer and the
/// settings window both use this one, so they cannot drift apart.
struct LaunchAtLoginToggle: View {
    @State private var isEnabled = LaunchAtLogin.isEnabled
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            Text("Open at Login")
                .font(.caption)
            Toggle("", isOn: $isEnabled)
                .toggleStyle(.switch)
                .scaleEffect(0.55)
                .tint(AppColors.brand)
                .labelsHidden()
                .onChange(of: isEnabled) { _, newValue in
                    LaunchAtLogin.set(newValue)
                    isEnabled = LaunchAtLogin.isEnabled
                }
        }
        .opacity(isHovered ? 1.0 : 0.45)
        .animation(.easeInOut(duration: 0.2), value: isHovered)
        .onHover { isHovered = $0 }
        // The menu panel lives as long as the app, so the state is read again each time
        // it shows, in case Settings or System Settings changed it meanwhile.
        .onAppear { isEnabled = LaunchAtLogin.isEnabled }
    }
}
