import Foundation

/// A release newer than the running app, and its page on GitHub.
public struct NewerRelease: Equatable, Sendable {
    public let version: String
    public let page: URL
}

/// What GitHub's answer about the latest release means for the running app.
public enum ReleaseAnswer: Equatable, Sendable {
    case newer(NewerRelease)
    case upToDate
    case noRelease
    case rateLimited
    case failed

    public init(statusCode: Int?, body: Data, repo: String, running: String) {
        switch statusCode {
        case 200:
            guard let latest = try? JSONDecoder().decode(LatestRelease.self, from: body) else {
                self = .failed
                return
            }
            self.init(tag: latest.tagName, page: latest.htmlURL, repo: repo, running: running)
        case 404:
            self = .noRelease
        case 403, 429:
            self = .rateLimited
        default:
            self = .failed
        }
    }

    /// The same judgement for a release an earlier run saved: the app may have caught up.
    public init(tag: String, page: URL, repo: String, running: String) {
        guard let version = ReleaseLink.version(fromTag: tag), ReleaseLink.isReleasePage(page, repo: repo) else {
            self = .failed
            return
        }
        self = ReleaseVersion.isNewer(version, than: running)
            ? .newer(NewerRelease(version: version, page: page))
            : .upToDate
    }

    /// Whether the next check waits a day. A failure is tried again within the hour, but not
    /// a rate limit, which more requests only make worse.
    public var countsAsChecked: Bool { self != .failed }
}

/// The two fields of GitHub's "latest release" response the check uses.
private struct LatestRelease: Decodable {
    let tagName: String
    let htmlURL: URL

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }
}
