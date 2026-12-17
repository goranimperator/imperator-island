import Foundation
import Testing
@testable import IslandCore

@Suite("The link to the exact notification")
struct NotificationLinkTests {
    private func row(_ request: [String: Any], extra: [String: Any]? = nil) throws -> Data {
        var request = request
        if let extra {
            request["usda"] = try NSKeyedArchiver.archivedData(withRootObject: extra as NSDictionary, requiringSecureCoding: true)
        }
        return try PropertyListSerialization.data(fromPropertyList: ["req": request], format: .binary, options: 0)
    }

    private func link(_ bundle: String, _ data: Data) -> String? {
        NotificationLink.find(inPlist: data, bundleIdentifier: bundle)?.absoluteString
    }

    @Test("Messages: the click link the sender set")
    func messages() throws {
        let url = "messages://open?message-guid=ABC&groupid=any;-;anna"
        #expect(link("com.apple.MobileSMS", try row(["titl": "Anna", "durl": url])) == url)
    }

    @Test("Mail: the message link, not the mailbox address beside it")
    func mail() throws {
        let data = try row(["titl": "Anna"], extra: [
            "a": "imap://account/%5BGmail%5D/All%20Mail", "b": "message:%3C1.2@mail.example%3E",
        ])
        #expect(link("com.apple.mail", data) == "message:%3C1.2@mail.example%3E")
    }

    /// The shapes Claude Desktop writes: a chat has a route, a session of Claude Code only
    /// its id.
    @Test("Claude: a chat, a session on this Mac and one in the cloud")
    func claude() throws {
        let bundle = "com.anthropic.claudefordesktop"
        let id = "0b9c1f2e-1234-4abc-9def-0123456789ab"
        let chat = ["type": "generic", "sessionId": "session_01AB", "route": "/chat/\(id)"]
        #expect(link(bundle, try row([:], extra: chat)) == "claude://claude.ai/chat/\(id)")
        let local = ["type": "idle_notification", "sessionId": "local_\(id)", "product": "code"]
        #expect(link(bundle, try row([:], extra: local)) == "claude://claude.ai/epitaxy/local_\(id)")
        #expect(link(bundle, try row([:], extra: ["sessionId": "session_01AB"])) == "claude://code/session_01AB")
        #expect(link(bundle, try row([:], extra: ["sessionId": "local_\(id)", "product": "cowork"])) == nil)
        #expect(link(bundle, try row([:], extra: ["sessionId": "local_x&y=1"])) == nil)
        #expect(link(bundle, try row([:], extra: ["route": "/settings/../x?y"])) == nil)
    }

    @Test("No link: web pages, files, other apps' data and broken rows")
    func none() throws {
        for url in ["https://example.com", "file:///etc/hosts", "not a link", ""] {
            #expect(link("com.example.app", try row(["durl": url])) == nil)
        }
        #expect(link("com.example.app", try row([:], extra: ["b": "message:%3C1@x%3E"])) == nil)
        #expect(link("com.apple.mail", try row(["usda": Data([1, 2, 3])])) == nil)
        #expect(link("com.apple.mail", Data([0])) == nil)
    }
}
