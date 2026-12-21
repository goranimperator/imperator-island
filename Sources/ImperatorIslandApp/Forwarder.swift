import AppKit
import Foundation
import IslandCore
import Observation
import os

/// Sends the notifications the user chose to the iPhone, as iMessages to their own Apple
/// Account. Off until the user turns it on, and nothing is sent for an app that was not
/// chosen. What is sent, and when, is `ForwardPolicy`; this class keeps the settings, the
/// queue and the answer, and never writes notification text anywhere.
@Observable
@MainActor
final class Forwarder {
    static let shared = Forwarder()

    enum Status: Equatable {
        case idle
        case sent(Date)
        case failed(String)
    }

    private static let seenKey = "forwardSeenApps"
    /// One message a second at most, and a short line: Messages is not a firehose.
    private static let spacing: Duration = .seconds(1)
    private static let queueLimit = 20

    var settings: ForwardSettings {
        didSet {
            guard settings != oldValue else { return }
            Self.save(settings, to: defaults)
        }
    }

    /// Every app that has delivered a notification while the app ran: its name by bundle
    /// identifier, for the list the user chooses from.
    private(set) var seenApps: [String: String]
    private(set) var status: Status = .idle

    @ObservationIgnored private var echo = ForwardEcho()
    @ObservationIgnored private var pending: [String] = []
    @ObservationIgnored private var draining = false
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "forward")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.settings = Self.load(from: defaults)
        self.seenApps = defaults.dictionary(forKey: Self.seenKey) as? [String: String] ?? [:]
    }

    /// True for the forwarded text coming back as a Messages notification: it must not be
    /// forwarded again, and the island must not show the Mac's own copy.
    func isEcho(_ notification: IslandNotification) -> Bool {
        echo.isEcho(notification, at: .now)
    }

    /// Offered every notification the reader delivers.
    func handle(_ notification: IslandNotification, appName: String, isAway: Bool) {
        remember(notification.bundleIdentifier, name: appName)
        let decision = ForwardPolicy.decide(
            notification,
            appName: appName,
            settings: settings,
            context: ForwardContext(isAway: isAway, now: .now, ownBundleIdentifier: AppIdentity.bundleIdentifier),
            echo: echo
        )
        guard case .send(let text) = decision else { return }
        enqueue(text)
    }

    /// The Test button: one fixed line, whatever the chosen apps and the away rule say.
    func sendTest() {
        enqueue("Imperator Island: this is a test. If you can read it, your iPhone gets notifications from this Mac.")
    }

    private func remember(_ bundleIdentifier: String, name: String) {
        let key = bundleIdentifier.lowercased()
        guard !key.isEmpty, seenApps[key] != name else { return }
        seenApps[key] = name
        defaults.set(seenApps, forKey: Self.seenKey)
    }

    private func enqueue(_ text: String) {
        pending.append(text)
        if pending.count > Self.queueLimit {
            logger.notice("forward queue full, dropped \(self.pending.count - Self.queueLimit) oldest")
            pending.removeFirst(pending.count - Self.queueLimit)
        }
        guard !draining else { return }
        draining = true
        Task { await drain() }
    }

    private func drain() async {
        defer { draining = false }
        while !pending.isEmpty {
            let text = pending.removeFirst()
            // Recorded before it is sent: the copy can come back before the send returns.
            echo.record(text, at: .now)
            let outcome = await MessagesSender.send(text)
            switch outcome {
            case .sent:
                status = .sent(.now)
                logger.info("forward sent")
            case .needsPermission:
                // Asking again for every queued line would only repeat the question.
                pending.removeAll()
                status = .failed("Allow Imperator Island to control Messages: System Settings, Privacy & Security, Automation.")
                logger.error("forward blocked: Automation for Messages is not allowed")
            case .noAccount:
                pending.removeAll()
                status = .failed("Messages has no iMessage account. Sign in to iMessage on this Mac.")
                logger.error("forward failed: no iMessage account")
            case .failed(let code):
                status = .failed("Messages did not take it (error \(code)).")
                logger.error("forward failed: error \(code)")
            }
            if !pending.isEmpty { try? await Task.sleep(for: Self.spacing) }
        }
    }

    private static func load(from defaults: UserDefaults) -> ForwardSettings {
        guard let data = defaults.data(forKey: ForwardSettings.storageKey),
              let value = try? JSONDecoder().decode(ForwardSettings.self, from: data) else { return ForwardSettings() }
        return value
    }

    private static func save(_ settings: ForwardSettings, to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: ForwardSettings.storageKey)
    }
}
