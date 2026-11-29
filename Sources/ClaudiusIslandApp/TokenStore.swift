import Foundation
import Security

/// The token lives in one place: the file the hook script reads. Storing a second
/// copy in the Keychain added nothing and could block the launching thread behind a
/// system prompt, which left the receiver unstarted with no visible reason.
enum TokenStore {
    static func loadOrCreate() -> String {
        if let existing = tokenFromFile() { return existing }
        let token = generate()
        AppPaths.writeTokenFile(token)
        return token
    }

    private static func tokenFromFile() -> String? {
        guard let data = try? Data(contentsOf: AppPaths.tokenFile),
              let text = String(data: data, encoding: .utf8)
        else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func rotate() -> String {
        let token = generate()
        AppPaths.writeTokenFile(token)
        return token
    }

    private static func generate() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            return UUID().uuidString.replacingOccurrences(of: "-", with: "")
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

enum AppPaths {
    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("ClaudiusIsland", isDirectory: true)
    }

    static var eventsFile: URL { supportDirectory.appendingPathComponent("events.json") }

    /// The hook script reads the token from this file, so the token never has to
    /// appear in settings.json, which the owner backs up to git.
    static var tokenFile: URL { supportDirectory.appendingPathComponent("token") }

    static func ensureSupportDirectory() {
        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
    }

    static func writeTokenFile(_ token: String) {
        ensureSupportDirectory()
        let url = tokenFile
        try? Data(token.utf8).write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
