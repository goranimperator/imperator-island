import Foundation

public struct HTTPRequest: Sendable, Equatable {
    public var method: String
    public var path: String
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, headers: [String: String], body: Data) {
        self.method = method
        self.path = path
        self.headers = headers
        self.body = body
    }

    public func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }
}

public enum HTTPParseError: Error, Equatable {
    case incomplete
    case malformedRequestLine
    case malformedHeader
    case unsupportedTransferEncoding
    case invalidContentLength
    case bodyTooLarge
}

public enum HTTPParser {
    public static let maxHeaderBytes = 16 * 1024
    public static let maxBodyBytes = 1024 * 1024

    /// Parses one request from the buffer. Throws `.incomplete` while more bytes are needed,
    /// so the caller can keep reading without guessing at lengths.
    public static func parse(_ data: Data) throws -> HTTPRequest {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else {
            if data.count > maxHeaderBytes { throw HTTPParseError.malformedHeader }
            throw HTTPParseError.incomplete
        }
        if headerEnd.lowerBound > maxHeaderBytes { throw HTTPParseError.malformedHeader }

        let headText = String(decoding: data[data.startIndex..<headerEnd.lowerBound], as: UTF8.self)
        var lines = headText.components(separatedBy: "\r\n")
        guard !lines.isEmpty else { throw HTTPParseError.malformedRequestLine }

        let requestLine = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: true)
        guard requestLine.count == 3 else { throw HTTPParseError.malformedRequestLine }
        let method = String(requestLine[0]).uppercased()
        let target = String(requestLine[1])
        guard requestLine[2].hasPrefix("HTTP/") else { throw HTTPParseError.malformedRequestLine }

        var headers: [String: String] = [:]
        for line in lines where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { throw HTTPParseError.malformedHeader }
            let name = line[line.startIndex..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { throw HTTPParseError.malformedHeader }
            if let existing = headers[name] {
                if name == "content-length", existing != value {
                    throw HTTPParseError.invalidContentLength
                }
                headers[name] = existing + ", " + value
            } else {
                headers[name] = value
            }
        }

        if let encoding = headers["transfer-encoding"], !encoding.isEmpty {
            throw HTTPParseError.unsupportedTransferEncoding
        }

        var bodyLength = 0
        if let raw = headers["content-length"] {
            guard !raw.contains(",") else { throw HTTPParseError.invalidContentLength }
            guard let value = Int(raw), value >= 0 else { throw HTTPParseError.invalidContentLength }
            guard !raw.hasPrefix("+") else { throw HTTPParseError.invalidContentLength }
            bodyLength = value
        }
        if bodyLength > maxBodyBytes { throw HTTPParseError.bodyTooLarge }

        let bodyStart = headerEnd.upperBound
        let available = data.distance(from: bodyStart, to: data.endIndex)
        guard available >= bodyLength else { throw HTTPParseError.incomplete }
        let body = data[bodyStart..<data.index(bodyStart, offsetBy: bodyLength)]

        return HTTPRequest(method: method, path: target, headers: headers, body: Data(body))
    }
}

public struct HTTPResponse: Sendable, Equatable {
    public var status: Int
    public var reason: String
    public var body: Data
    public var contentType: String?

    public init(status: Int, reason: String, body: Data = Data(), contentType: String? = nil) {
        self.status = status
        self.reason = reason
        self.body = body
        self.contentType = contentType
    }

    public static func empty(_ status: Int, _ reason: String) -> HTTPResponse {
        HTTPResponse(status: status, reason: reason)
    }

    public static func json(_ status: Int, _ reason: String, body: Data) -> HTTPResponse {
        HTTPResponse(status: status, reason: reason, body: body, contentType: "application/json")
    }

    public func serialized() -> Data {
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Connection: close\r\n"
        if let contentType { head += "Content-Type: \(contentType)\r\n" }
        head += "\r\n"
        var out = Data(head.utf8)
        out.append(body)
        return out
    }
}

public enum TokenAuth {
    /// Constant time comparison, so a wrong token reveals nothing about the right one.
    public static func matches(_ header: String?, token: String) -> Bool {
        guard let header, !token.isEmpty else { return false }
        let prefix = "Bearer "
        guard header.hasPrefix(prefix) else { return false }
        let supplied = Array(header.dropFirst(prefix.count).utf8)
        let expected = Array(token.utf8)
        guard supplied.count == expected.count else { return false }
        var difference: UInt8 = 0
        for index in 0..<expected.count {
            difference |= supplied[index] ^ expected[index]
        }
        return difference == 0
    }
}
