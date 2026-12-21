import Foundation
import Testing

@testable import IslandCore

private func note(
    _ bundle: String = "com.apple.mail",
    title: String = "Quote for Q1",
    subtitle: String = "",
    body: String = "The numbers are fine"
) -> IslandNotification {
    IslandNotification(
        id: 1,
        bundleIdentifier: bundle,
        title: title,
        subtitle: subtitle,
        body: body,
        deliveredAt: Date(timeIntervalSinceReferenceDate: 800_000_090)
    )
}

private func settings(
    enabled: Bool = true,
    apps: [String] = ["com.apple.mail"],
    content: ForwardContent = .titleOnly,
    onlyWhenAway: Bool = false
) -> ForwardSettings {
    var value = ForwardSettings()
    value.isEnabled = enabled
    value.content = content
    value.onlyWhenAway = onlyWhenAway
    for app in apps { value.set(app, chosen: true) }
    return value
}

private let now = Date(timeIntervalSinceReferenceDate: 800_000_100)
private let own = "com.goranimperator.ImperatorIsland"

private func decide(
    _ notification: IslandNotification = note(),
    settings: ForwardSettings = settings(),
    away: Bool = true,
    echo: ForwardEcho = ForwardEcho()
) -> ForwardDecision {
    ForwardPolicy.decide(
        notification,
        appName: "Mail",
        settings: settings,
        context: ForwardContext(isAway: away, now: now, ownBundleIdentifier: own),
        echo: echo
    )
}

@Suite("Forward policy")
struct ForwardPolicyTests {
    @Test("Nothing is sent by default")
    func offByDefault() {
        #expect(decide(settings: ForwardSettings()) == .skip(.disabled))
        #expect(ForwardSettings().apps.isEmpty)
        #expect(!ForwardSettings().isEnabled)
    }

    @Test("A chosen app is sent while forwarding is on")
    func chosenApp() {
        #expect(decide() == .send("Mail: Quote for Q1"))
    }

    @Test("An app that was not chosen is never sent")
    func notChosen() {
        #expect(decide(note("com.apple.Safari")) == .skip(.appNotChosen))
    }

    @Test("A bundle identifier matches whatever its capitals")
    func caseInsensitive() {
        #expect(decide(note("COM.Apple.Mail")) == .send("Mail: Quote for Q1"))
    }

    @Test("This app's own notifications are never forwarded, even if chosen")
    func ownApp() {
        let result = decide(note(own), settings: settings(apps: [own]))
        #expect(result == .skip(.ownApp))
    }

    @Test("Switched off, nothing goes even for a chosen app")
    func switchedOff() {
        #expect(decide(settings: settings(enabled: false)) == .skip(.disabled))
    }

    @Test("Only when away: a Mac in use sends nothing, a Mac left alone sends")
    func onlyWhenAway() {
        let setting = settings(onlyWhenAway: true)
        #expect(decide(settings: setting, away: false) == .skip(.notAway))
        #expect(decide(settings: setting, away: true) == .send("Mail: Quote for Q1"))
    }

    @Test("A text that came back from Messages is skipped")
    func echoIsSkipped() {
        var echo = ForwardEcho()
        echo.record("Mail: Quote for Q1", at: now)
        let comingBack = note("com.apple.MobileSMS", title: "Me", body: "Mail: Quote for Q1")
        let result = decide(comingBack, settings: settings(apps: ["com.apple.MobileSMS"]), echo: echo)
        #expect(result == .skip(.echo))
    }

    @Test("A notification delivered long ago is not sent")
    func stale() {
        let old = IslandNotification(
            id: 2, bundleIdentifier: "com.apple.mail", title: "Old", subtitle: "", body: "",
            deliveredAt: now.addingTimeInterval(-ForwardPolicy.maxAge - 1)
        )
        #expect(decide(old) == .skip(.stale))
        let fresh = IslandNotification(
            id: 3, bundleIdentifier: "com.apple.mail", title: "New", subtitle: "", body: "",
            deliveredAt: now.addingTimeInterval(-ForwardPolicy.maxAge + 5)
        )
        #expect(decide(fresh) == .send("Mail: New"))
    }

    @Test("Nothing is sent without an app name")
    func noAppName() {
        let result = ForwardPolicy.decide(
            note(), appName: "  ", settings: settings(),
            context: ForwardContext(isAway: true, now: now, ownBundleIdentifier: own), echo: ForwardEcho()
        )
        #expect(result == .skip(.nothingToSay))
    }

    @Test("Settings survive being stored and read back")
    func codable() throws {
        let value = settings(apps: ["com.apple.mail", "com.tinyspeck.slackmacgap"], content: .full, onlyWhenAway: true)
        let data = try JSONEncoder().encode(value)
        #expect(try JSONDecoder().decode(ForwardSettings.self, from: data) == value)
    }
}

@Suite("Forward payload")
struct ForwardPayloadTests {
    @Test("Title only sends the app and the headline and not the text")
    func titleOnly() {
        let text = ForwardPayload.text(for: note(subtitle: "Sub", body: "Secret body"), appName: "Mail", content: .titleOnly)
        #expect(text == "Mail: Quote for Q1")
        #expect(text?.contains("Secret") == false)
        #expect(text?.contains("Sub") == false)
    }

    @Test("App name only sends nothing about the notification")
    func appNameOnly() {
        let text = ForwardPayload.text(for: note(subtitle: "Sub", body: "Secret body"), appName: "Mail", content: .appNameOnly)
        #expect(text == "Mail: new notification")
    }

    @Test("Full sends headline, subtitle and text on their own lines")
    func full() {
        let text = ForwardPayload.text(for: note(subtitle: "Thread", body: "Hello"), appName: "Mail", content: .full)
        #expect(text == "Mail: Quote for Q1\nThread\nHello")
    }

    @Test("A notification with no headline still says which app")
    func noTitle() {
        #expect(ForwardPayload.text(for: note(title: ""), appName: "Mail", content: .titleOnly) == "Mail: new notification")
        #expect(ForwardPayload.text(for: note(title: "", body: "Hi"), appName: "Mail", content: .full) == "Mail\nHi")
    }

    @Test("A long text is cut to the limit and says so")
    func longText() throws {
        let long = String(repeating: "a", count: 5000)
        let text = try #require(ForwardPayload.text(for: note(body: long), appName: "Mail", content: .full))
        #expect(text.count == ForwardPayload.maxLength)
        #expect(text.hasSuffix("..."))
    }

    @Test("A short text is left alone")
    func shortText() {
        #expect(ForwardPayload.cut("short") == "short")
    }
}

@Suite("Forward echo")
struct ForwardEchoTests {
    private let sentAt = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func incoming(_ body: String) -> IslandNotification {
        note("com.apple.MobileSMS", title: "Me", body: body)
    }

    @Test("The same text coming back is an echo")
    func sameText() {
        var echo = ForwardEcho()
        echo.record("Mail: Quote for Q1", at: sentAt)
        #expect(echo.isEcho(incoming("Mail: Quote for Q1"), at: sentAt.addingTimeInterval(3)))
    }

    @Test("White space differences do not hide an echo")
    func whitespace() {
        var echo = ForwardEcho()
        echo.record("Mail: Quote\nfor   Q1", at: sentAt)
        #expect(echo.isEcho(incoming("Mail: Quote for Q1"), at: sentAt.addingTimeInterval(1)))
    }

    @Test("A banner that cut a long text short is still an echo")
    func truncated() {
        var echo = ForwardEcho()
        echo.record("Mail: Quote for Q1 with a long text after it", at: sentAt)
        #expect(echo.isEcho(incoming("Mail: Quote for Q1 with a long..."), at: sentAt.addingTimeInterval(1)))
    }

    @Test("A different message is not an echo")
    func different() {
        var echo = ForwardEcho()
        echo.record("Mail: Quote for Q1", at: sentAt)
        #expect(!echo.isEcho(incoming("Dinner tonight?"), at: sentAt.addingTimeInterval(1)))
    }

    @Test("A short text only matches whole, never as a prefix")
    func shortPrefix() {
        var echo = ForwardEcho()
        echo.record("Mail: Quote for Q1", at: sentAt)
        #expect(!echo.isEcho(incoming("Mail"), at: sentAt.addingTimeInterval(1)))
    }

    @Test("After the window a text is no longer an echo")
    func expires() {
        var echo = ForwardEcho()
        echo.record("Mail: Quote for Q1", at: sentAt)
        #expect(!echo.isEcho(incoming("Mail: Quote for Q1"), at: sentAt.addingTimeInterval(ForwardEcho.window + 1)))
    }

    @Test("Nothing sent means nothing is an echo, and an empty body never is")
    func empty() {
        let echo = ForwardEcho()
        #expect(!echo.isEcho(incoming("anything"), at: sentAt))
        var some = ForwardEcho()
        some.record("x", at: sentAt)
        #expect(!some.isEcho(incoming(""), at: sentAt))
    }

    @Test("Only the newest fifty texts are kept")
    func capacity() {
        var echo = ForwardEcho()
        for index in 0..<60 { echo.record("message number \(index)", at: sentAt) }
        #expect(!echo.isEcho(incoming("message number 0"), at: sentAt))
        #expect(echo.isEcho(incoming("message number 59"), at: sentAt))
    }
}

@Suite("Messages script")
struct MessagesScriptTests {
    @Test("A plain text becomes one string literal")
    func plain() {
        #expect(MessagesScript.quoted("Mail: Hello") == "\"Mail: Hello\"")
    }

    @Test("Quotes and backslashes are escaped")
    func escapes() {
        #expect(MessagesScript.quoted("say \"hi\" \\ bye") == "\"say \\\"hi\\\" \\\\ bye\"")
    }

    @Test("A line break becomes linefeed between two literals")
    func lines() {
        #expect(MessagesScript.quoted("a\nb") == "\"a\" & linefeed & \"b\"")
        #expect(MessagesScript.quoted("a\r\nb\rc") == "\"a\" & linefeed & \"b\" & linefeed & \"c\"")
    }

    @Test("Control characters are dropped")
    func control() {
        #expect(MessagesScript.quoted("a\u{07}b\u{1B}c") == "\"abc\"")
    }

    @Test("Text that tries to end the string and run a command stays inside the literal")
    func injection() {
        let hostile = "\"; do shell script \"touch /tmp/pwned\" --"
        let quoted = MessagesScript.quoted(hostile)
        #expect(quoted == "\"\\\"; do shell script \\\"touch /tmp/pwned\\\" --\"")
        // Every quote inside the literal is escaped: only the first and last are bare.
        let inner = quoted.dropFirst().dropLast()
        var previous: Character = " "
        for character in inner {
            if character == "\"" { #expect(previous == "\\") }
            previous = character
        }
    }

    @Test("The whole script compiles, with an awkward text in it")
    func compiles() {
        let source = MessagesScript.sendSource(text: "Mail: \"Quote\" \\ for Q1\nsecond line \u{00E5}\u{00E4}\u{00F6} \u{1F600}")
        var error: NSDictionary?
        let script = NSAppleScript(source: source)
        #expect(script?.compileAndReturnError(&error) == true, "\(String(describing: error))")
    }
}
