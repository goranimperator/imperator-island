import AppKit
import IslandCore
import Observation
import SwiftUI
import UserNotifications

/// Tells the user when a newer release is out.
///
/// Once a day, it asks GitHub for the latest published release of this repo and compares
/// its tag with the running version. That one request is the app's only network traffic,
/// and nothing goes with it but the app's name and version as the User-Agent GitHub
/// requires. A newer version shows in Settings and as one macOS notification per version;
/// clicking either opens the release page. Installing stays manual: this app is not
/// notarized, so it does not replace itself.
///
/// The notification permission is asked for the first time there is an update to report,
/// not at first launch. The switch in Settings turns the daily check off. GitHub answers
/// 404 for a repo that has no release and for one that is private, and the check cannot
/// tell them apart, so both read as "No release published yet".
@MainActor
@Observable
final class UpdateChecker: NSObject {
    static let shared = UpdateChecker()

    enum Status: Equatable {
        case idle
        case checking
        case answered(ReleaseAnswer)
    }

    private(set) var status: Status = .idle

    /// The newer release, if there is one.
    var available: NewerRelease? {
        if case .answered(.newer(let release)) = status { return release }
        return nil
    }

    /// The repository the check asks about, as GitHub names it.
    private static let repoSlug = "goranimperator/imperator-island"
    private static let appName = AppIdentity.name
    private static let userAgentName = "Imperator-Island"

    static let enabledKey = "checkForUpdates"
    static let lastCheckKey = "lastUpdateCheck"
    private static let notifiedKey = "notifiedUpdateVersion"
    static let knownVersionKey = "knownUpdateVersion"
    static let knownPageKey = "knownUpdatePage"
    private static let interval: TimeInterval = 24 * 60 * 60
    private static let latestURL = URL(string: "https://api.github.com/repos/\(repoSlug)/releases/latest")!

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
    }

    /// On by default; read through `object(forKey:)` because `bool(forKey:)` reports an
    /// unset key as false.
    var isEnabled: Bool {
        defaults.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    static var currentVersion: String {
        Bundle.main.shortVersion ?? "0"
    }

    func start() {
        UNUserNotificationCenter.current().delegate = self
        restoreKnownRelease()
        // An hourly tick that only checks once a day has passed, so a Mac that slept
        // through the 24-hour mark still checks soon after it wakes, and a failed check
        // is retried within the hour.
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { _ in
            Task { @MainActor in UpdateChecker.shared.checkIfDue() }
        }
        timer?.tolerance = 5 * 60
        checkIfDue()
    }

    /// A day has passed since the last check, or that check lies ahead: a clock that was wrong
    /// would otherwise stop the check until it caught up.
    var isDue: Bool {
        let elapsed = Date().timeIntervalSince1970 - defaults.double(forKey: Self.lastCheckKey)
        return isEnabled && !(0..<Self.interval).contains(elapsed)
    }

    func checkIfDue() {
        guard isDue else { return }
        Task { await check() }
    }

    /// Checks now. Check Now in Settings calls this directly, which is an explicit
    /// request and so runs even with the daily check switched off.
    func check() async {
        guard status != .checking else { return }
        let known = available
        status = .checking
        let answer = await askGitHub()
        if answer.countsAsChecked {
            defaults.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
        }
        switch answer {
        case .newer(let release):
            status = .answered(answer)
            save(release)
            await notifyOnce(release)
        case .upToDate, .noRelease:
            status = .answered(answer)
            save(nil)
        case .rateLimited, .failed:
            // The release found earlier is still out, so a check without an answer keeps it.
            status = .answered(known.map(ReleaseAnswer.newer) ?? answer)
        }
    }

    private func askGitHub() async -> ReleaseAnswer {
        var request = URLRequest(url: Self.latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("\(Self.userAgentName)/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        guard let (body, response) = try? await URLSession.shared.data(for: request) else { return .failed }
        return ReleaseAnswer(
            statusCode: (response as? HTTPURLResponse)?.statusCode,
            body: body,
            repo: Self.repoSlug,
            running: Self.currentVersion
        )
    }

    /// Kept between runs, so a relaunch shows the release again without asking.
    private func save(_ release: NewerRelease?) {
        defaults.set(release?.version, forKey: Self.knownVersionKey)
        defaults.set(release?.page.absoluteString, forKey: Self.knownPageKey)
    }

    /// Only while the daily check is on: without it, a release that was taken back would stay.
    func restoreKnownRelease() {
        guard isEnabled, let version = defaults.string(forKey: Self.knownVersionKey),
              let page = defaults.string(forKey: Self.knownPageKey).flatMap(URL.init(string:)) else { return }
        let answer = ReleaseAnswer(tag: version, page: page, repo: Self.repoSlug, running: Self.currentVersion)
        guard case .newer = answer else { return save(nil) }
        status = .answered(answer)
    }

    /// Opens a release page of this repo, and nothing else: the link comes from a network
    /// response, or from a notification's user info.
    static func open(_ url: URL) {
        guard ReleaseLink.isReleasePage(url, repo: repoSlug) else { return }
        NSWorkspace.shared.open(url)
    }

    /// One notification per version, and the permission question only once there is
    /// something to say.
    private func notifyOnce(_ release: NewerRelease) async {
        guard defaults.string(forKey: Self.notifiedKey) != release.version else { return }
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(Self.appName) \(release.version) is available"
        content.body = "You have \(Self.currentVersion). Click to open the release page."
        content.userInfo = ["url": release.page.absoluteString]
        let request = UNNotificationRequest(identifier: "update-\(release.version)", content: content, trigger: nil)
        try? await center.add(request)
        defaults.set(release.version, forKey: Self.notifiedKey)
    }
}

extension UpdateChecker: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let string = response.notification.request.content.userInfo["url"] as? String,
              let url = URL(string: string) else { return }
        await MainActor.run { UpdateChecker.open(url) }
    }

    /// Show the banner even when the app is frontmost.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

/// The Settings window's Updates section, as in Imperator FinderTerminal: the switch, then
/// the last result with the running version beside Download and Check Now.
struct UpdateRows: View {
    @AppStorage(UpdateChecker.enabledKey) private var checkForUpdates = true

    private var checker: UpdateChecker { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SwitchRow(title: "Check for updates", isOn: $checkForUpdates)
                .onChange(of: checkForUpdates) { _, on in
                    if on { checker.checkIfDue() }
                }

            RowDivider()

            HStack(spacing: 8) {
                // .secondary, not .tertiary: this line carries the answer the user came
                // for, and tertiary measures 2.25:1 on this background, under the 4.5:1
                // WCAG AA wants.
                Text(status)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                if let available = checker.available {
                    Button(action: { UpdateChecker.open(available.page) }) {
                        Text("Download").font(.caption)
                    }
                    .buttonStyle(PressedButtonStyle())
                }
                // Runs even with the switch off: asking is explicit.
                Button(action: { Task { await checker.check() } }) {
                    Text("Check Now").font(.caption)
                }
                .buttonStyle(PressedButtonStyle())
                .disabled(checker.status == .checking)
            }
            .padding(.vertical, 10)
        }
    }

    /// The last result, with the running version.
    private var status: String {
        let current = UpdateChecker.currentVersion
        switch checker.status {
        case .idle: return "Version \(current)"
        case .checking: return "Checking\u{2026}"
        case .answered(.upToDate): return "Up to date, version \(current)"
        case .answered(.noRelease): return "No release published yet, version \(current)"
        case .answered(.failed): return "Could not check for updates"
        case .answered(.rateLimited): return "GitHub is limiting requests, try again later"
        case .answered(.newer(let release)): return "Version \(release.version) is available"
        }
    }
}
