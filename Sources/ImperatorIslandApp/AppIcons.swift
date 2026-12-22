import AppKit
import Foundation
import IslandCore
import UniformTypeIdentifiers

/// Resolves the icon and the display name for a bundle identifier, cached because
/// the island asks on every frame it is measured.
@MainActor
enum AppIcons {
    private static var names: [String: String] = [:]
    /// A long session sees every app on the Mac, and an unbounded icon cache is memory that
    /// never comes back.
    private static let images: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 32
        return cache
    }()

    static func name(for bundleIdentifier: String) -> String {
        if let cached = names[bundleIdentifier] { return cached }
        let resolved = resolveName(bundleIdentifier)
        names[bundleIdentifier] = resolved
        return resolved
    }

    static func image(for bundleIdentifier: String) -> NSImage {
        let key = bundleIdentifier as NSString
        if let cached = images.object(forKey: key) { return cached }
        let resolved = resolveImage(bundleIdentifier)
        images.setObject(resolved, forKey: key)
        return resolved
    }

    static func bundle(forApplicationAt url: URL) -> Bundle? {
        // Cryptex apps are symlinks. A bundle read through the link can come back
        // empty, which is how Safari and Mail lost their name and identifier.
        Bundle(url: url.resolvingSymlinksInPath()) ?? Bundle(url: url)
    }

    static func name(forApplicationAt url: URL) -> String {
        let bundle = bundle(forApplicationAt: url)
        let display = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        let name = bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
        let fallback = url.deletingPathExtension().lastPathComponent
        return display ?? name ?? fallback
    }

    static func image(forApplicationAt url: URL) -> NSImage {
        // Cryptex apps return a generic icon unless the symlink is resolved first.
        let resolved = url.resolvingSymlinksInPath().fileSystemPath
        return NSWorkspace.shared.icon(forFile: resolved)
    }

    private static func resolveName(_ bundleIdentifier: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return name(forApplicationAt: url)
        }
        // A web app or a helper with no bundle on disk still deserves a label.
        let tail = bundleIdentifier.split(separator: ".").last.map(String.init) ?? bundleIdentifier
        return tail.isEmpty ? bundleIdentifier : tail
    }

    private static func resolveImage(_ bundleIdentifier: String) -> NSImage {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return NSWorkspace.shared.icon(for: .application)
        }
        return image(forApplicationAt: url)
    }
}
