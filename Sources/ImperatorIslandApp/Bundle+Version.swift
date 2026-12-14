import Foundation

extension Bundle {
    /// `CFBundleShortVersionString`, or nil when the bundle has none. Each caller chooses
    /// its own fallback for a build that carries no version.
    var shortVersion: String? {
        object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    /// `CFBundleVersion`, the build number.
    var buildVersion: String? {
        object(forInfoDictionaryKey: "CFBundleVersion") as? String
    }
}
