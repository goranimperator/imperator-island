import Foundation
import Testing

@testable import IslandCore

@Suite("Release answer")
struct ReleaseAnswerTests {
    private let page = "https://github.com/owner/app/releases/tag/v2"

    private func body(tag: String, page: String) -> Data {
        Data(#"{"tag_name": "\#(tag)", "html_url": "\#(page)", "name": "ignored"}"#.utf8)
    }

    private func answer(_ code: Int?, _ body: Data = Data()) -> ReleaseAnswer {
        ReleaseAnswer(statusCode: code, body: body, repo: "owner/app", running: "1.1.0.0")
    }

    @Test("A newer tag is a release to show")
    func newer() throws {
        let release = NewerRelease(version: "1.1.0.1", page: try #require(URL(string: page)))
        #expect(answer(200, body(tag: "v1.1.0.1", page: page)) == .newer(release))
    }

    @Test("The running version and an older one are up to date")
    func upToDate() {
        #expect(answer(200, body(tag: "v1.1.0.0", page: page)) == .upToDate)
        #expect(answer(200, body(tag: "v1.0.0", page: page)) == .upToDate)
    }

    @Test("An answer that cannot be read does not count as the day's check")
    func unreadable() {
        let answers = [
            answer(200, body(tag: "nightly", page: page)),
            answer(200, body(tag: "v2.0", page: "https://evil.example/releases")),
            answer(200, Data("<html>".utf8)),
            answer(500),
            answer(nil)
        ]
        for answer in answers {
            #expect(answer == .failed)
            #expect(!answer.countsAsChecked)
        }
    }

    @Test("No release and a rate limit are answers, so the next check waits a day")
    func answersThatCount() {
        #expect(answer(404) == .noRelease)
        #expect(answer(403) == .rateLimited)
        #expect(answer(429) == .rateLimited)
        for code in [404, 403, 429] { #expect(answer(code).countsAsChecked) }
        #expect(answer(200, body(tag: "v1.0", page: page)).countsAsChecked)
        #expect(answer(200, body(tag: "v2.0", page: page)).countsAsChecked)
    }

    @Test("A saved release is shown again only while the running app is older")
    func savedRelease() throws {
        let page = try #require(URL(string: page))
        func saved(_ version: String, running: String) -> ReleaseAnswer {
            ReleaseAnswer(tag: version, page: page, repo: "owner/app", running: running)
        }
        #expect(saved("1.2.0.0", running: "1.1.0.0") == .newer(NewerRelease(version: "1.2.0.0", page: page)))
        #expect(saved("1.2.0.0", running: "1.2.0.0") == .upToDate)
        #expect(ReleaseAnswer(tag: "1.2.0.0", page: page, repo: "other/app", running: "1.1.0.0") == .failed)
    }
}
