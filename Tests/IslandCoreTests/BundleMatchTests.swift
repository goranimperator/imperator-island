import Testing
@testable import IslandCore

@Suite("Bundle matching")
struct BundleMatchTests {

    @Test("The exact identifier matches")
    func exactIdentifierMatches() {
        #expect(BundleMatch.matches(activated: "com.apple.mail", bundleIdentifier: "com.apple.mail"))
    }

    @Test("Two unrelated apps do not match")
    func unrelatedAppsDoNotMatch() {
        #expect(!BundleMatch.matches(activated: "com.apple.mail", bundleIdentifier: "com.tinyspeck.slackmacgap"))
        #expect(!BundleMatch.matches(activated: "", bundleIdentifier: "com.apple.mail"))
        #expect(!BundleMatch.matches(activated: "com.apple.mail", bundleIdentifier: ""))
    }

    @Test("A sub identifier of the activated app matches")
    func subIdentifierMatches() {
        #expect(BundleMatch.matches(activated: "com.apple.Safari", bundleIdentifier: "com.apple.Safari.WebApp"))
        #expect(BundleMatch.matches(activated: "com.apple.Safari.WebApp", bundleIdentifier: "com.apple.Safari"))
    }

    @Test("Case does not decide a match")
    func caseDoesNotDecide() {
        // Measured on this Mac: NSRunningApplication says com.apple.ScriptEditor2, the
        // notification store says com.apple.scripteditor2.
        #expect(BundleMatch.matches(activated: "com.apple.ScriptEditor2", bundleIdentifier: "com.apple.scripteditor2"))
    }

    @Test("A shared prefix is not a match without the dot boundary")
    func prefixWithoutBoundaryDoesNotMatch() {
        #expect(!BundleMatch.matches(activated: "com.apple.mail", bundleIdentifier: "com.apple.mailbox"))
    }

    @Test("A bare identifier cannot match half the system")
    func bareIdentifierDoesNotMatch() {
        #expect(!BundleMatch.matches(activated: "com", bundleIdentifier: "com.apple.mail"))
    }
}
