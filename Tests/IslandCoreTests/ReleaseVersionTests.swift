import Testing
@testable import IslandCore

@Suite("Release version")
struct ReleaseVersionTests {
    @Test("Versions compare as numbers, not as text")
    func comparesAsNumbers() {
        #expect(ReleaseVersion.isNewer("1.10.0", than: "1.9.0"))
        #expect(ReleaseVersion.isNewer("v2.0.0", than: "1.99.99"))
        #expect(!ReleaseVersion.isNewer("1.9.0", than: "1.10.0"))
    }

    @Test("The same version is not an update")
    func sameVersionIsNotNewer() {
        #expect(!ReleaseVersion.isNewer("v1.2.3", than: "1.2.3"))
        #expect(!ReleaseVersion.isNewer("1.2", than: "1.2.0"), "missing components count as zero")
    }

    @Test("A leading v is optional")
    func leadingVIsOptional() {
        #expect(ReleaseVersion("v1.0.1") == ReleaseVersion("1.0.1"))
        #expect(ReleaseVersion("V3.0")?.components == [3, 0])
    }

    @Test("Text that is not a version is never an update")
    func unreadableTagsAreIgnored() {
        #expect(ReleaseVersion("nightly") == nil)
        #expect(ReleaseVersion("1.2.0-beta") == nil)
        #expect(ReleaseVersion("") == nil)
        #expect(ReleaseVersion("1..2") == nil)
        #expect(ReleaseVersion("1.٣") == nil, "only ASCII digits")
        #expect(!ReleaseVersion.isNewer("nightly", than: "0.1.0"))
        #expect(!ReleaseVersion.isNewer("2.0.0", than: "unknown"))
    }

    @Test("The first version, 0.1.0, is older than 0.1.1")
    func patchLevelCounts() {
        #expect(ReleaseVersion.isNewer("0.1.1", than: "0.1.0"))
        #expect(ReleaseVersion.isNewer("0.2", than: "0.1.9"))
    }
}
