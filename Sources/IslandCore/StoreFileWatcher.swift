import Darwin
import Dispatch
import Foundation

/// Says when the daemon wrote to the store, within milliseconds and without asking.
///
/// The store is SQLite in WAL mode. A new row goes to `db-wal`, and `db` itself only changes
/// when the log is moved into it, which can be many notifications later. So both files are
/// watched. A descriptor keeps pointing at the file it was opened on, so the folder is watched
/// as well, and a store file that was created or replaced there is opened again.
///
/// Every call and every callback runs on `queue`.
public final class StoreFileWatcher: @unchecked Sendable {
    public enum Change: Equatable, Sendable {
        /// A store file was written to, created or replaced.
        case written
        /// The folder itself was moved or removed, and the store with it.
        case folderReplaced
    }

    private struct OpenFile {
        let source: DispatchSourceFileSystemObject
        let inode: UInt64
    }

    private let queue: DispatchQueue
    private let onChange: @Sendable (Change) -> Void
    private let folder: URL
    private let files: [URL]
    private var openFolder: OpenFile?
    private var openFiles: [URL: OpenFile] = [:]

    public init(databaseURL: URL, queue: DispatchQueue, onChange: @escaping @Sendable (Change) -> Void) {
        self.queue = queue
        self.onChange = onChange
        self.folder = databaseURL.deletingLastPathComponent()
        self.files = [databaseURL, URL(filePath: databaseURL.fileSystemPath + "-wal", directoryHint: .checkFileSystem)]
    }

    deinit { stop() }

    /// Whether a write to any part of the store will be reported. False without Full Disk
    /// Access, and while the store or its log does not exist.
    public var seesEveryWrite: Bool {
        openFolder != nil && openFiles.count == files.count
    }

    /// Opens whatever is not open yet. Safe to repeat. A folder gets no event when one of its
    /// parents moves, so the folder that is open is compared with the one at the path.
    public func start() {
        if let openFolder, openFolder.inode != inode(of: folder) { stop() }
        if openFolder == nil {
            openFolder = open(folder, events: [.write, .delete, .rename, .revoke]) { [weak self] event in
                self?.folderChanged(event)
            }
        }
        reopenFiles()
    }

    public func stop() {
        openFolder?.source.cancel()
        openFolder = nil
        for file in openFiles.values { file.source.cancel() }
        openFiles.removeAll()
    }

    private func folderChanged(_ event: DispatchSource.FileSystemEvent) {
        guard event.isDisjoint(with: [.delete, .rename, .revoke]) else {
            stop()
            start()
            onChange(.folderReplaced)
            return
        }
        // A row can be written between the moment a file appears and the moment it is opened
        // here, so a file that was just opened counts as written to.
        if reopenFiles() { onChange(.written) }
    }

    /// Returns whether a file was opened or lost.
    @discardableResult
    private func reopenFiles() -> Bool {
        var changed = false
        for file in files {
            let current = inode(of: file)
            if let open = openFiles[file] {
                if open.inode == current { continue }
                open.source.cancel()
                openFiles[file] = nil
                changed = true
            }
            guard current != nil, let opened = open(file, events: [.write, .extend], handler: { [weak self] _ in
                self?.onChange(.written)
            }) else { continue }
            openFiles[file] = opened
            changed = true
        }
        return changed
    }

    private func inode(of url: URL) -> UInt64? {
        var info = stat()
        return stat(url.fileSystemPath, &info) == 0 ? info.st_ino : nil
    }

    private func open(
        _ url: URL,
        events: DispatchSource.FileSystemEvent,
        handler: @escaping @Sendable (DispatchSource.FileSystemEvent) -> Void
    ) -> OpenFile? {
        let descriptor = Darwin.open(url.fileSystemPath, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        var info = stat()
        fstat(descriptor, &info)
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: events,
            queue: queue
        )
        // Weak: an event can already be on its way when the watcher lets go of the source.
        source.setEventHandler { [weak source] in
            if let source { handler(source.data) }
        }
        source.setCancelHandler { close(descriptor) }
        source.activate()
        return OpenFile(source: source, inode: info.st_ino)
    }
}
