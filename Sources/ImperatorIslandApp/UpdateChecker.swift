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

    struct Release: Equatable {
        let version: String
        let page: URL
    }

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case noRelease
        case failed
        case rateLimited
        case available(Release)
    }

    private(set) var status: Status = .idle

    /// The newer release, if there is one.
    var available: Release? {
        if case .available(let release) = status { return release }
        return nil
    }

    /// The repository the check asks about, as GitHub names it.
    private static let repoSlug = "goranimperator/imperator-island"
    private static let appName = AppIdentity.name
    private static let userAgentName = "Imperator-Island"

    static let enabledKey = "checkForUpdates"
    private static let lastCheckKey = "lastUpdateCheck"
    private static let notifiedKey = "notifiedUpdateVersion"
    private static let interval: TimeInterval = 24 * 60 * 60
    private static let latestURL = URL(string: "https://api.github.com/repos/\(repoSlug)/releases/latest")!

    @ObservationIgnored private var timer: Timer?

    /// On by default; read through `object(forKey:)` because `bool(forKey:)` reports an
    /// unset key as false.
    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    static var currentVersion: String {
        Bundle.main.shortVersion ?? "0"
    }

    func start() {
        UNUserNotificationCenter.current().delegate = self
        // An hourly tick that only checks once a day has passed, so a Mac that slept
        // through the 24-hour mark still checks soon after it wakes, and a failed check
        // is retried within the hour.
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { _ in
            Task { @MainActor in UpdateChecker.shared.checkIfDue() }
        }
        checkIfDue()
    }

    func checkIfDue() {
        guard isEnabled else { return }
        let last = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        guard Date().timeIntervalSince1970 - last >= Self.interval else { return }
        Task { await check() }
    }

    /// Checks now. Check Now in Settings calls this directly, which is an explicit
    /// request and so runs even with the daily check switched off.
    func check() async {
        guard status != .checking else { return }
        status = .checking

        var request = URLRequest(url: Self.latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("\(Self.userAgentName)/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode
            guard code == 200 else {
                switch code {
                case 404:
                    // A real answer, not a failure: it counts toward the daily interval.
                    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
                    status = .noRelease
                case 403, 429:
                    // GitHub is limiting this address. Asking again within the hour only
                    // makes it worse, so this counts toward the daily interval too.
                    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
                    status = .rateLimited
                default:
                    status = .failed
                }
                return
            }
            let latest = try JSONDecoder().decode(LatestRelease.self, from: data)
            // Only a successful check counts toward the daily interval, so a failure is
            // retried on the next hourly tick.
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)

            guard let version = ReleaseLink.version(fromTag: latest.tagName),
                  ReleaseLink.isReleasePage(latest.htmlURL, repo: Self.repoSlug) else {
                status = .failed
                return
            }
            guard ReleaseVersion.isNewer(version, than: Self.currentVersion) else {
                status = .upToDate
                return
            }
            let release = Release(version: version, page: latest.htmlURL)
            status = .available(release)
            await notifyOnce(release)
        } catch {
            status = .failed
        }
    }

    /// Opens a release page of this repo, and nothing else: the link comes from a network
    /// response, or from a notification's user info.
    static func open(_ url: URL) {
        guard ReleaseLink.isReleasePage(url, repo: repoSlug) else { return }
        NSWorkspace.shared.open(url)
    }

    /// One notification per version, and the permission question only once there is
    /// something to say.
    private func notifyOnce(_ release: Release) async {
        guard UserDefaults.standard.string(forKey: Self.notifiedKey) != release.version else { return }
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(Self.appName) \(release.version) is available"
        content.body = "You have \(Self.currentVersion). Click to open the release page."
        content.userInfo = ["url": release.page.absoluteString]
        let request = UNNotificationRequest(identifier: "update-\(release.version)", content: content, trigger: nil)
        try? await center.add(request)
        UserDefaults.standard.set(release.version, forKey: Self.notifiedKey)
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

/// The two fields of GitHub's "latest release" response the check uses.
private nonisolated struct LatestRelease: Decodable {
    let tagName: String
    let htmlURL: URL

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }
}

/// The Settings window's Updates section, as in Imperator FinderTerminal: the switch, then
/// the last result with the running version beside Download and Check Now.
struct UpdateRows: View {
    @AppStorage(UpdateChecker.enabledKey) private var checkForUpdates = true

    private var checker: UpdateChecker { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Check for updates")
                    .font(.system(size: 13))
                Spacer()
                Toggle("Check for updates", isOn: $checkForUpdates)
                    .toggleStyle(.switch)
                    .scaleEffect(0.55, anchor: .trailing)
                    .tint(AppColors.brand)
                    .labelsHidden()
                    .onChange(of: checkForUpdates) { _, on in
                        if on { checker.checkIfDue() }
                    }
            }
            .frame(height: 16)
            .padding(.vertical, 10)

            Divider().opacity(0.5)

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
        case .upToDate: return "Up to date, version \(current)"
        case .noRelease: return "No release published yet, version \(current)"
        case .failed: return "Could not check for updates"
        case .rateLimited: return "GitHub is limiting requests, try again later"
        case .available(let release): return "Version \(release.version) is available"
        }
    }
}
