import Darwin
import Foundation

/// The store files seen from the outside: which file it is, its size and when it was last
/// written. Two equal signatures mean that nothing was written in between. Costs one `stat`
/// per file.
public struct StoreSignature: Equatable, Sendable {
    private struct File: Equatable, Sendable {
        let inode: UInt64
        let size: Int64
        let seconds: Int
        let nanoseconds: Int

        init?(path: String) {
            var info = stat()
            guard stat(path, &info) == 0 else { return nil }
            inode = info.st_ino
            size = info.st_size
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
        }
    }

    private let database: File
    /// New rows are written here first, so this is the part that changes.
    private let log: File?

    /// Nil when there is no store at the path, or none this process may look at.
    public init?(of databaseURL: URL) {
        guard let database = File(path: databaseURL.path) else { return nil }
        self.database = database
        self.log = File(path: databaseURL.path + "-wal")
    }
}
