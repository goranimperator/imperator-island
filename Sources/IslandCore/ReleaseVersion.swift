import Foundation

/// A release version such as `v1.4.0`, compared as numbers: `1.10.0` is newer than
/// `1.9.0`, which a text comparison gets wrong.
public struct ReleaseVersion: Comparable, Equatable, Sendable {
    public let components: [Int]

    /// Accepts an optional leading `v` and dot separated numbers, nothing else, so a tag
    /// like `nightly` or `1.2.0-beta` never reads as a version.
    public init?(_ text: String) {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") { trimmed.removeFirst() }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber),
                  let number = Int(part) else { return nil }
            numbers.append(number)
        }
        components = numbers
    }

    /// Missing trailing components count as zero, so `1.2` equals `1.2.0`.
    public static func < (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        return false
    }

    public static func == (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }

    /// True when `tag` names a version newer than `current`. Anything either side
    /// cannot read as a version is not an update.
    public static func isNewer(_ tag: String, than current: String) -> Bool {
        guard let latest = ReleaseVersion(tag), let installed = ReleaseVersion(current) else { return false }
        return latest > installed
    }
}
