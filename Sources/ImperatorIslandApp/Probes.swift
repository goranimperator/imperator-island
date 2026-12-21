#if PROBES
import AppKit
import Foundation
import IslandCore
import os

/// Developer runs that drive the island without a mouse and exit. They exist only in a
/// build made with `make bundle PROBES=1`: a normal build has none of this code, because
/// a flag such as `--probe-clear` would borrow the app's access for any program that can
/// start it. Each probe names its flag; none of them runs in a normal launch.
extension AppDelegate {

    /// Developer runs that drive the island without a mouse and exit. Each one names its
    /// flag; none of them runs in a normal launch.
    func runProbes(model: IslandModel) {
        let arguments = CommandLine.arguments
        if arguments.contains("--probe-overlap") {
            openSettings()
            model.present(
                probeNotification(title: "Overlap probe", body: "Settings window is open behind this pill"),
                appName: "Mail"
            )
            exitAfter(seconds: 14)
        }
        if arguments.contains("--probe-list") {
            // Lets the reader ingest whatever is really in the store, then opens the list
            // without a click, so the capsules and the height limit can be photographed.
            Task { @MainActor in
                // The queue shows one pill at a time, so the list must be opened while an
                // item is up: expand on the first tick that finds one.
                for _ in 0..<150 {
                    if self.model?.phase == .collapsed, self.model?.item != nil {
                        self.logger.info("probe list: rows \(self.model?.rows.count ?? -1, privacy: .public)")
                        self.model?.expand()
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }
                try? await Task.sleep(for: .seconds(14))
                exit(0)
            }
        }
        if arguments.contains("--probe-clear") {
            // Clears the real Notification Center. Nothing asks first, here or in the app;
            // the flag is the decision. The answer is logged rather than drawn in a button.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(12))
                self.logger.info("probe clear: rows \(self.model?.rows.count ?? -1, privacy: .public)")
                self.clearAll()
                try? await Task.sleep(for: .seconds(10))
                exit(0)
            }
        }
        if arguments.contains("--probe-rows") {
            model.present(
                probeNotification(
                    title: "Bounce finished",
                    subtitle: "Bounce",
                    body: "Song: Imperator Theme. Bounce to ~/Music/imperator-theme-bounce-final.wav"
                ),
                appName: "Mail"
            )
            model.present(
                probeNotification(bundleIdentifier: "com.apple.Safari", title: "Build finished", body: "Twelve tests passed"),
                appName: "Safari"
            )
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.2))
                self.model?.expand()
                try? await Task.sleep(for: .seconds(8))
                exit(0)
            }
        }
        if arguments.contains("--samples") {
            // Twenty (or as many as the flag asks for) made-up notifications with real app icons, in memory only: nothing is
            // written to the store. They sit beside whatever the reader finds, and Clear all
            // removes them from the list as it does the real ones, and clears the real store.
            // A number after the flag loads that many: `--samples 10`.
            let count = arguments.firstIndex(of: "--samples").flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil }
            for item in GalleryWindow.items(id: { _ in syntheticID() }).prefix(count ?? .max).reversed() {
                model.present(item.notification, appName: item.appName)
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                self.model?.expand()
            }
        }
        if arguments.contains("--gallery") {
            GalleryWindow.show()
        }
        if arguments.contains("--settings") {
            openSettings()
        }
        if arguments.contains("--panel") {
            // Opens the menu bar panel without a click, a second after launch so the
            // status item has its place in the bar, for measuring and photographing it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.openMenuPanel()
            }
        }
        if arguments.contains("--probe-clear-row") {
            // Clears the second row the way a full swipe does, four seconds after the start,
            // so the exit can be filmed with screenshots.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(4))
                guard let model = self.model, model.rows.count >= 2 else { return }
                let id = model.rows[1].id
                model.swipeBegan(id)
                model.swipeMoved(id, by: IslandLayout.bannerWidth, at: 0.01)
                model.swipeEnded(id)
                print("CLEAR started")
                fflush(stdout)
            }
        }
        if arguments.contains("--probe-forward") {
            runForwardProbe()
        }
        if arguments.contains("--probe-swipe") {
            runSwipeProbe(live: arguments.contains("--probe-swipe-live"))
        }
        if arguments.contains("--probe-morph") {
            runMorphProbe()
        }
        if let flag = arguments.firstIndex(of: "--probe-press"), arguments.count > flag + 3 {
            // Presses one real notification: sender, the sender's name, and the id of the row.
            // It takes the same way as a click, so the test app's notifications can be used.
            NotificationOpener.open(
                IslandNotification(
                    id: syntheticID(), bundleIdentifier: arguments[flag + 1], title: "Probe", subtitle: "", body: "",
                    deliveredAt: .now, centerID: UUID(uuidString: arguments[flag + 3])
                ),
                appName: arguments[flag + 2]
            )
            exitAfter(seconds: 4)
        }
        if arguments.contains("--probe-store") {
            let rows: String
            switch NotificationDatabase.resolve() {
            case .found(let store):
                rows = (try? store.withSnapshot { snapshot in
                    let schema = try snapshot.schemaSummary().map { "\($0.table)=\($0.rows)" }.joined(separator: " ")
                    return "\(store.databaseURL.path) count \(try snapshot.recordCount()) newest \(try snapshot.maxRecordID()) tables [\(schema)]"
                }) ?? "\(store.databaseURL.path) unreadable"
            case .permissionDenied(let path):
                rows = "permission denied at \(path)"
            case .missing:
                rows = "missing"
            }
            logger.info("probe store: \(rows, privacy: .public)")
            exit(0)
        }
    }

    func exitAfter(seconds: Double) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            exit(0)
        }
    }

    /// Drives the morph without a mouse and prints the window size every 20 ms, so the
    /// union frame and the 0.30 s snap can be read from a terminal. Same path as a
    /// double click: `expand` and `collapse` are what the click calls.
    func runMorphProbe() {
        model?.present(probeNotification(title: "Morph probe", body: "First row"), appName: "Mail")

        Task { @MainActor in
            let start = Date.now
            let log: @MainActor (String) -> Void = { label in
                let t = Date.now.timeIntervalSince(start)
                let geo = self.island?.probeGeometry
                let frame = geo?.frame ?? .zero
                let hosting = geo?.hosting ?? .zero
                let islandLeft = frame.minX + (frame.width - (geo?.contentWidth ?? 0)) / 2
                print(
                    String(
                        format: "%@ t=%.3f win x=%.1f w=%.0f top=%.0f hosting x=%.1f w=%.0f content=%.0f island left=%.1f right=%.1f mid=%.1f",
                        label, t, frame.minX, frame.width, frame.maxY, hosting.minX, hosting.width, geo?.contentWidth ?? 0,
                        islandLeft, islandLeft + (geo?.contentWidth ?? 0), islandLeft + (geo?.contentWidth ?? 0) / 2
                    )
                )
            }
            // Long holds: a screenshot takes about a tenth of a second, so the pill and
            // the list each stay up long enough to be caught mid movement.
            try? await Task.sleep(for: .milliseconds(2500))
            log("before expand")
            self.model?.expand()
            for _ in 0..<125 {
                try? await Task.sleep(for: .milliseconds(20))
                log("expanding")
            }
            self.model?.collapse()
            for _ in 0..<75 {
                try? await Task.sleep(for: .milliseconds(20))
                log("collapsing")
            }
            exit(0)
        }
    }

    /// Opens the list over the made up notifications and holds four rows in four states for a
    /// screenshot: closed, open, half way, and ready to clear. With `live`, it prints where
    /// the rows are on the screen and every change of a row's reveal, so a script can swipe
    /// them with real scroll events and read the answer.
    func runSwipeProbe(live: Bool) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            guard let model = self.model else { return }
            let rows = model.rows
            guard rows.count >= 4 else { print("SWIPE too few rows \(rows.count)"); return }
            let width = IslandLayout.bannerWidth
            if live {
                guard let island = self.island else { return }
                let hosting = island.content.hostingView
                let screenHeight = NSScreen.screens.first?.frame.height ?? 0
                for (index, row) in rows.prefix(3).enumerated() {
                    guard let frame = model.rowFrames[row.id] else { print("ROW \(index) no frame"); continue }
                    let local = hosting.isFlipped ? CGPoint(x: frame.midX, y: frame.midY)
                        : CGPoint(x: frame.midX, y: hosting.bounds.height - frame.midY)
                    let screen = island.panel.convertPoint(toScreen: hosting.convert(local, to: nil))
                    print("ROW \(index) \(Int(screen.x)) \(Int(screenHeight - screen.y)) \(Int(frame.width))")
                }
                fflush(stdout)
                var last = [CGFloat](repeating: 0, count: 3)
                var lastCount = -1
                for _ in 0..<600 {
                    try? await Task.sleep(for: .milliseconds(50))
                    if model.rows.count != lastCount {
                        lastCount = model.rows.count
                        print("COUNT \(lastCount)")
                        fflush(stdout)
                    }
                    for (index, row) in rows.prefix(3).enumerated() {
                        let now = model.swipeState(for: row.id).reveal.rounded()
                        if now != last[index] {
                            last[index] = now
                            print("REVEAL \(index) \(Int(now))")
                            fflush(stdout)
                        }
                    }
                }
                exit(0)
            }
            let opened = model.swipeState(for: rows[1].id)
            opened.begin()
            opened.drag(by: IslandLayout.rowSwipeReveal, at: 0.1, rowWidth: width)
            _ = opened.end(rowWidth: width)
            let half = model.swipeState(for: rows[2].id)
            half.begin()
            half.drag(by: 45, at: 0.1, rowWidth: width)
            let armed = model.swipeState(for: rows[3].id)
            armed.begin()
            armed.drag(by: 250, at: 0.1, rowWidth: width)
            print("SWIPE states set")
            fflush(stdout)
            try? await Task.sleep(for: .seconds(40))
            exit(0)
        }
    }

    /// Sends one real iMessage to the user's own Apple Account through the whole path: the
    /// policy, the queue, the sender and Messages. It uses its own settings domain, so the
    /// real settings are never touched, and it checks that the text coming back is
    /// recognised as an echo. The notification's body must not be in what is sent.
    func runForwardProbe() {
        Task { @MainActor in
            let suite = AppIdentity.bundleIdentifier + ".probe"
            let defaults = UserDefaults(suiteName: suite) ?? .standard
            defaults.removePersistentDomain(forName: suite)
            let forwarder = Forwarder(defaults: defaults)
            forwarder.settings.isEnabled = true
            forwarder.settings.set("com.apple.mail", chosen: true)
            forwarder.settings.onlyWhenAway = false
            forwarder.settings.content = .titleOnly
            let notification = probeNotification(
                bundleIdentifier: "com.apple.mail",
                title: "Imperator forward probe",
                body: "private body that must stay on this Mac"
            )
            forwarder.handle(notification, appName: "Mail", isAway: false)
            for _ in 0..<600 {
                try? await Task.sleep(for: .milliseconds(100))
                if forwarder.status != .idle { break }
            }
            print("FORWARD status \(forwarder.status)")
            let comingBack = IslandNotification(
                id: -1, bundleIdentifier: "com.apple.MobileSMS", title: "Me", subtitle: "",
                body: "Mail: Imperator forward probe", deliveredAt: .now
            )
            print("FORWARD echo \(forwarder.isEcho(comingBack))")
            let other = IslandNotification(
                id: -2, bundleIdentifier: "com.apple.MobileSMS", title: "Anna", subtitle: "",
                body: "Dinner tonight?", deliveredAt: .now
            )
            print("FORWARD other \(forwarder.isEcho(other))")
            fflush(stdout)
            exit(0)
        }
    }
}
#endif
