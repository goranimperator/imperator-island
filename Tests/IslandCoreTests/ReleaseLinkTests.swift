import Foundation
import Testing

@testable import IslandCore

@Suite("Release link")
struct ReleaseLinkTests {
    private let repo = "owner/app"

    @Test("A plain version tag gives its version")
    func goodTags() {
        #expect(ReleaseLink.version(fromTag: "v1.2.3") == "1.2.3")
        #expect(ReleaseLink.version(fromTag: "1.2") == "1.2")
        #expect(ReleaseLink.version(fromTag: "v10.0.14") == "10.0.14")
        #expect(ReleaseLink.version(fromTag: "v1.1.0.0") == "1.1.0.0")
    }

    @Test("Anything but digits and dots is refused")
    func badTags() {
        for tag in ["", "v", "1", "1.2.3.4.5", "v1..2", "1.2.3-beta", "1.2.3 ", "v1.2.x", "<b>1.0</b>", "１.２", "1.2.3\n"] {
            #expect(ReleaseLink.version(fromTag: tag) == nil, "tag \(tag.debugDescription)")
        }
    }

    @Test("A release page of the repo is accepted")
    func goodPages() throws {
        for path in ["releases", "releases/tag/v1.0.0", "releases/latest"] {
            let url = try #require(URL(string: "https://github.com/owner/app/\(path)"))
            #expect(ReleaseLink.isReleasePage(url, repo: repo), "\(path)")
        }
    }

    @Test("A path that climbs out of the releases is refused, spelled out or encoded")
    func climbingPages() throws {
        let paths = [
            "releases/../../../evil/app/releases/tag/v9.0.0",
            "releases/%2e%2E/%2E%2e/%2e%2e/evil/app",
            "releases/..%2f..%2fevil",
            "releases/..\\..\\evil",
            "releases/tag/.."
        ]
        for path in paths {
            let url = try #require(URL(string: "https://github.com/owner/app/\(path)"))
            #expect(!ReleaseLink.isReleasePage(url, repo: repo), "\(path)")
        }
    }

    @Test("Another host, repo, scheme or path is refused")
    func badPages() throws {
        let urls = [
            "http://github.com/owner/app/releases",
            "https://evil.example/owner/app/releases",
            "https://github.com/other/app/releases",
            "https://github.com/owner/app",
            "https://github.com/owner/app/releasesx",
            "https://github.com/owner/app/issues",
            "https://github.com:8443/owner/app/releases",
            "https://user@github.com/owner/app/releases",
            "https://github.com.evil.example/owner/app/releases"
        ]
        for string in urls {
            let url = try #require(URL(string: string))
            #expect(!ReleaseLink.isReleasePage(url, repo: repo), "\(string)")
        }
    }
}
