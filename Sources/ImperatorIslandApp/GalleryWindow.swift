import AppKit
import IslandCore
import SwiftUI

/// Twenty banners in an ordinary window that stays open, so the design can be looked at
/// and compared without racing the island's own timers. Run with `--gallery`; quit with
/// Cmd+Q. It reads nothing from the store and sends nothing anywhere.
@MainActor
enum GalleryWindow {
    private static var window: NSWindow?

    /// One made-up notification: the sender's bundle id and name, then the text.
    struct Sample {
        let bundleIdentifier: String
        let appName: String
        let title: String
        let subtitle: String
        let body: String

        init(_ bundleIdentifier: String, _ appName: String, _ title: String, _ subtitle: String, _ body: String) {
            self.bundleIdentifier = bundleIdentifier
            self.appName = appName
            self.title = title
            self.subtitle = subtitle
            self.body = body
        }
    }

    static let samples: [Sample] = [
        Sample("com.apple.mail", "Mail", "Anna Lindqvist", "Re: Offert Q1", "Hej Goran, jag har tittat på siffrorna och det ser bra ut, men vi behöver prata om leveransdatumet innan vi går vidare."),
        Sample("com.apple.MobileSMS", "Messages", "Maja", "", "Kommer du till middagen ikväll?"),
        Sample("com.anthropic.claudefordesktop", "Claude", "Claude", "", "Task finished: the build passes and all 136 tests are green, ready for review whenever you are."),
        Sample("com.apple.mail", "Mail", "Bounce finished", "Song: Imperator Theme", "Bounce to /Users/goran/Music/imperator-theme-bounce-final.wav"),
        Sample("com.apple.Safari", "Safari", "Download complete", "", "report.pdf"),
        Sample("com.apple.mail", "Mail", "Peter Ek", "Fakturaunderlag november", "Bifogar underlaget, hör av dig om något saknas."),
        Sample("com.apple.MobileSMS", "Messages", "Sara", "", "Ok!"),
        Sample("com.apple.mail", "Mail", "GitHub", "[imperator-island] Run failed", "CI / build (push) failed in 1m 12s"),
        Sample("com.apple.Safari", "Safari", "Friend suggestion: Diana Pappig", "", "Jan Altemeier and 1 other are mutual friends."),
        Sample("com.apple.iCal", "Calendar", "Standup", "", "Starts in 5 minutes"),
        Sample("com.apple.MobileSMS", "Messages", "Mamma", "", "Glöm inte att ringa farmor, hon fyller år i morgon och har väntat på att du ska höra av dig."),
        Sample("com.apple.reminders", "Reminders", "Reminders", "", "Skicka offerten till Anna"),
        Sample("com.apple.mail", "Mail", "Skatteverket", "Din deklaration", "Du har ett nytt meddelande i din e-tjänst. Logga in för att läsa det."),
        Sample("com.apple.Safari", "Safari", "Build finished", "", "Twelve tests passed"),
        Sample("com.anthropic.claudefordesktop", "Claude", "Claude", "", "Waiting for your answer"),
        Sample("com.apple.MobileSMS", "Messages", "Johan", "", "Jag är påväg, 10 min"),
        Sample("com.apple.mail", "Mail", "Stripe", "You received a payment", "A payment of SEK 12,400.00 from Acme AB has been deposited to your account."),
        Sample("com.apple.iCal", "Calendar", "Tandläkare", "", "Imorgon 08:30"),
        Sample("com.apple.Safari", "Safari", "Software Update", "", "macOS 27.2.1 is ready to install."),
        Sample("com.apple.mail", "Mail", "Lisa", "Re: Re: Re: Mötet", "Perfekt, då ses vi på torsdag kl 10 hos er och går igenom resten tillsammans.")
    ]

    /// The samples as list entries, newest first, each a few minutes older than the one
    /// before. `id` gives each one its record id.
    static func items(id: (Int) -> Int64) -> [IslandModel.Item] {
        samples.enumerated().map { index, sample in
            IslandModel.Item(
                notification: IslandNotification(
                    id: id(index),
                    bundleIdentifier: sample.bundleIdentifier,
                    title: sample.title,
                    subtitle: sample.subtitle,
                    body: sample.body,
                    deliveredAt: Date(timeIntervalSinceNow: Double(-index) * 420)
                ),
                appName: sample.appName
            )
        }
    }

    static func show() {
        let items = items { Int64(-5000 - $0) }
        let width = IslandLayout.bannerWidth
        let root = ScrollView {
            VStack(spacing: 10) {
                ForEach(items, id: \.id) { item in
                    CollapsedPill(item: item)
                        .frame(width: width)
                        .modifier(BannerGlass(radius: IslandLayout.bannerCorner))
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.04, blue: 0.12), Color(red: 0.22, green: 0.14, blue: 0.40), Color.black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width + 48, height: 900),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Imperator Island gallery"
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = NSHostingView(rootView: root)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = panel
    }
}
