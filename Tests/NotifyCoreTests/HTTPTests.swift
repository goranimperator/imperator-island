import XCTest
@testable import NotifyCore

final class HTTPTests: XCTestCase {

    private func request(_ head: String, body: String = "") -> Data {
        var text = head
        if !body.isEmpty { text += "Content-Length: \(body.utf8.count)\r\n" }
        text += "\r\n" + body
        return Data(text.utf8)
    }

    func testParsesPostWithBody() throws {
        let data = request("POST /event HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer abc\r\n", body: "{\"a\":1}")
        let parsed = try HTTPParser.parse(data)
        XCTAssertEqual(parsed.method, "POST")
        XCTAssertEqual(parsed.path, "/event")
        XCTAssertEqual(parsed.header("authorization"), "Bearer abc")
        XCTAssertEqual(String(decoding: parsed.body, as: UTF8.self), "{\"a\":1}")
    }

    func testIncompleteHeadAsksForMore() {
        let data = Data("POST /event HTTP/1.1\r\nHost: x\r\n".utf8)
        XCTAssertThrowsError(try HTTPParser.parse(data)) { error in
            XCTAssertEqual(error as? HTTPParseError, .incomplete)
        }
    }

    func testIncompleteBodyAsksForMore() {
        let data = Data("POST /event HTTP/1.1\r\nContent-Length: 50\r\n\r\n{}".utf8)
        XCTAssertThrowsError(try HTTPParser.parse(data)) { error in
            XCTAssertEqual(error as? HTTPParseError, .incomplete)
        }
    }

    func testRejectsInvalidContentLength() {
        for raw in ["abc", "-1", "1,2", "+5"] {
            let data = Data("POST /event HTTP/1.1\r\nContent-Length: \(raw)\r\n\r\n".utf8)
            XCTAssertThrowsError(try HTTPParser.parse(data), "accepted \(raw)") { error in
                XCTAssertEqual(error as? HTTPParseError, .invalidContentLength)
            }
        }
    }

    func testRejectsTransferEncoding() {
        let data = Data("POST /event HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n".utf8)
        XCTAssertThrowsError(try HTTPParser.parse(data)) { error in
            XCTAssertEqual(error as? HTTPParseError, .unsupportedTransferEncoding)
        }
    }

    func testRejectsOversizedBody() {
        let data = Data("POST /event HTTP/1.1\r\nContent-Length: \(HTTPParser.maxBodyBytes + 1)\r\n\r\n".utf8)
        XCTAssertThrowsError(try HTTPParser.parse(data)) { error in
            XCTAssertEqual(error as? HTTPParseError, .bodyTooLarge)
        }
    }

    func testMalformedRequestLine() {
        let data = Data("GARBAGE\r\n\r\n".utf8)
        XCTAssertThrowsError(try HTTPParser.parse(data)) { error in
            XCTAssertEqual(error as? HTTPParseError, .malformedRequestLine)
        }
    }

    func testTokenMatching() {
        XCTAssertTrue(TokenAuth.matches("Bearer secret", token: "secret"))
        XCTAssertFalse(TokenAuth.matches("Bearer secrets", token: "secret"))
        XCTAssertFalse(TokenAuth.matches("Basic secret", token: "secret"))
        XCTAssertFalse(TokenAuth.matches(nil, token: "secret"))
        XCTAssertFalse(TokenAuth.matches("Bearer ", token: ""))
    }

    func testResponseSerialisationHasExactLength() {
        let response = HTTPResponse.json(200, "OK", body: Data("{}".utf8))
        let text = String(decoding: response.serialized(), as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("HTTP/1.1 200 OK\r\n"))
        XCTAssertTrue(text.contains("Content-Length: 2\r\n"))
        XCTAssertTrue(text.hasSuffix("\r\n\r\n{}"))
    }
}
