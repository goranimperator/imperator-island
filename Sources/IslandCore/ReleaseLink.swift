import Foundation

/// What the update check trusts from a network answer. The tag and the page link come
/// from GitHub's response, so both are checked before they reach a notification, the
/// Settings row or the browser.
public enum ReleaseLink {
    /// The version in a tag such as `v1.2.3` or `v1.2.3.4`: digits and dots only, so nothing
    /// else a response carries can end up in a title or an identifier.
    public static func version(fromTag tag: String) -> String? {
        let bare = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let parts = bare.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...4).contains(parts.count) else { return nil }
        for part in parts {
            guard !part.isEmpty, part.count <= 6, part.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        }
        return bare
    }

    /// A page of the repo's releases on github.com over HTTPS, and nothing else: not
    /// another host, not another repo, not a path outside the releases.
    public static func isReleasePage(_ url: URL, repo: String) -> Bool {
        guard url.scheme == "https", url.host(percentEncoded: false)?.lowercased() == "github.com",
              url.port == nil, url.user == nil, url.password == nil else { return false }
        let path = url.path(percentEncoded: true)
        let prefix = "/\(repo)/releases"
        guard path == prefix || path.hasPrefix(prefix + "/") else { return false }
        // The browser follows `..`, encoded or not, and would end up in another repo.
        return !path.contains("%") && !path.split(separator: "/").contains("..")
    }
}
