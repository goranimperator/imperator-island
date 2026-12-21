import IslandCore
import Observation
import ServiceManagement
import SwiftUI
import os

/// The login item behind both Open at Login switches: the menu bar panel's footer and the
/// Settings window's General section (brandbook 6.4 and 7.2). One observed value, so a click
/// in either place shows in the other at once. It is read from macOS again whenever a switch
/// is about to show, since System Settings can change it too.
@MainActor
@Observable
final class LaunchAtLogin {
    static let shared = LaunchAtLogin()

    private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    @ObservationIgnored private var observer: NSObjectProtocol?
    /// Each read takes a ticket, and only the newest may write: a read started before a
    /// click could otherwise land after it and turn the switch back.
    @ObservationIgnored private var generation = 0

    /// One observer for the whole app: each switch used to refresh on every activation.
    private init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    @ObservationIgnored private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "login")

    /// Reads the login item from macOS.
    /// Asks the login items service off the main thread; the answer lands on main.
    func refresh() {
        generation += 1
        let ticket = generation
        Task {
            let enabled = await Self.readStatus()
            guard ticket == generation, isEnabled != enabled else { return }
            isEnabled = enabled
        }
    }

    @concurrent
    nonisolated private static func readStatus() async -> Bool {
        return SMAppService.mainApp.status == .enabled
    }

    /// The click, and the only path that writes. The switch follows it at once, then shows
    /// what macOS did rather than what was asked, so a refused registration snaps it back.
    func set(_ enabled: Bool) {
        isEnabled = enabled
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {
            // Registration can fail for a moved bundle; the log says why.
            logger.error("open at login failed: \(error.localizedDescription, privacy: .public)")
        }
        // A self-signed app is registered but waits for the user's approval in System
        // Settings, Login Items. Without a pointer there the switch just snaps back.
        if enabled, service.status == .requiresApproval {
            logger.notice("open at login needs approval in Login Items")
            SMAppService.openSystemSettingsLoginItems()
        }
        refresh()
    }
}

/// Brandbook 7.2: the label and the switch in the menu bar panel's footer, the switch scaled
/// from the label's side so the gap is 8pt as drawn.
struct LaunchAtLoginToggle: View {
    private let login = LaunchAtLogin.shared

    var body: some View {
        let isOn = login.isEnabled
        HStack(spacing: 8) {
            Text("Open at Login")
                .font(.caption)
            // A binding with an action, never onChange: a click is the only write.
            Toggle("Open at Login", isOn: Binding(get: { isOn }, set: { login.set($0) }))
                .toggleStyle(.switch)
                .scaleEffect(0.55, anchor: .leading)
                .tint(AppColors.brand)
                .labelsHidden()
        }
        // The switch keeps a 24pt layout height; the row is held to 16pt (7.2).
        .frame(height: 16)
        .onAppear { login.refresh() }
    }
}

/// Brandbook 6.4: Open at Login in the Settings window's General section, a 13pt label and
/// the switch scaled from its trailing edge.
struct LoginItemRow: View {
    private let login = LaunchAtLogin.shared

    var body: some View {
        let isOn = login.isEnabled
        HStack(spacing: 8) {
            Text("Open at Login")
                .font(.system(size: 13))
            Spacer()
            // A binding with an action, never onChange: a click is the only write.
            Toggle("Open at Login", isOn: Binding(get: { isOn }, set: { login.set($0) }))
                .toggleStyle(.switch)
                .scaleEffect(0.55, anchor: .trailing)
                .tint(AppColors.brand)
                .labelsHidden()
        }
        .frame(height: 16)
        .padding(.vertical, 10)
        .onAppear { login.refresh() }
    }
}
