import Testing

@testable import ImperatorIslandApp

@Suite("App icons")
struct AppIconsTests {
    @Test("An icon is looked up once", arguments: ["com.apple.finder", "com.example.no-such-app"])
    func keptBetweenCalls(bundleIdentifier: String) {
        #expect(AppIcons.image(for: bundleIdentifier) === AppIcons.image(for: bundleIdentifier))
    }

    @Test("An app that is not installed is called by the last part of its identifier")
    func missingApp() {
        #expect(AppIcons.name(for: "com.example.reader") == "reader")
        #expect(AppIcons.name(for: "reader") == "reader")
    }
}
