import Foundation
import IslandCore
import Testing

@testable import ImperatorIslandApp

@Suite("What VoiceOver says")
struct SpokenLabelTests {
    private let delivered = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func item(title: String) -> IslandModel.Item {
        IslandModel.Item(
            notification: IslandNotification(
                id: 1, bundleIdentifier: "com.apple.mail", title: title, subtitle: "", body: "Lunch?", deliveredAt: delivered
            ),
            appName: "Mail"
        )
    }

    @Test("The age is counted from the moment it is asked for")
    func ageFollowsTheClock() {
        #expect(item(title: "Anna").spokenLabel(now: delivered) == "Mail, Anna, Lunch?, now")
        #expect(item(title: "Anna").spokenLabel(now: delivered + 120) == "Mail, Anna, Lunch?, 2m ago")
    }

    @Test("A headline that is the app's name is said once")
    func nameOnce() {
        #expect(item(title: "Mail").spokenLabel(now: delivered) == "Mail, Lunch?, now")
    }
}
