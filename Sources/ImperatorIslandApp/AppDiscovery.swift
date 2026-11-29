import Foundation

/// Walks the folders apps live in and returns their bundle URLs. Runs off the main
/// thread: a machine with a slow external drive would otherwise freeze the sheet.
///
/// The rules come from the app picker note: fixed folders are scanned without a
/// depth limit, an external drive only three levels down, and never into an `.app`.
/// The walk uses `contentsOfDirectory(atPath:)` and not the URL based variant,
/// because the URL variant silently skips the Cryptex symlinks that Safari, Mail
/// and Maps live behind on macOS 15 and later.
nonisolated enum AppDiscovery {
    static let volumeScanDepth = 3
    static let skippedDirectoryNames: Set<String> = ["Backups.backupdb"]

    static func installedApps(scanExternalDrives: Bool) -> [URL] {
        let fileManager = FileManager.default
        var apps: [URL] = []

        var searchPaths = [
            "/Applications",
            "/System/Applications",
            fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
        ]

        let xcodeApps = "/Applications/Xcode.app/Contents/Applications"
        if fileManager.fileExists(atPath: xcodeApps) {
            searchPaths.append(xcodeApps)
        }

        for directory in searchPaths {
            collectApps(in: directory, into: &apps, depthRemaining: nil)
        }

        if scanExternalDrives {
            for volume in externalVolumes() {
                collectApps(in: volume.path, into: &apps, depthRemaining: volumeScanDepth)
            }
        }

        return apps.sorted {
            $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending
        }
    }

    static func externalVolumes() -> [URL] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsInternalKey,
            .volumeIsBrowsableKey,
            .volumeIsLocalKey,
            .volumeIsRootFileSystemKey
        ]

        guard let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else { return [] }

        return volumes.filter { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return false }
            guard values.volumeIsRootFileSystem != true,
                  values.volumeIsBrowsable == true,
                  values.volumeIsLocal == true,
                  values.volumeIsInternal != true else { return false }
            return values.volumeName != nil
        }
    }

    static func volumeName(for volume: URL) -> String {
        let name = try? volume.resourceValues(forKeys: [.volumeNameKey]).volumeName
        return name ?? volume.lastPathComponent
    }

    /// A top level `.app` is added and the walk moves on. Other directories are
    /// descended into until the depth cap runs out, `nil` meaning no cap.
    private static func collectApps(in directory: String, into apps: inout [URL], depthRemaining: Int?) {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(atPath: directory) else { return }

        for entry in entries where !entry.hasPrefix(".") {
            let fullPath = (directory as NSString).appendingPathComponent(entry)
            if entry.hasSuffix(".app") {
                apps.append(URL(fileURLWithPath: fullPath))
                continue
            }
            if skippedDirectoryNames.contains(entry) { continue }
            if let depthRemaining, depthRemaining <= 1 { continue }
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: fullPath, isDirectory: &isDirectory), isDirectory.boolValue {
                collectApps(in: fullPath, into: &apps, depthRemaining: depthRemaining.map { $0 - 1 })
            }
        }
    }
}
