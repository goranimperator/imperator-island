import Foundation
import Synchronization

/// The newest whole copy of the `db` file, with the signature of the file it came from.
/// The daemon writes new rows to the log and folds the log into `db` only now and then,
/// so most reads find `db` unchanged and need only the log. A copy is kept up to
/// `limit` bytes: a store larger than that is read again each time, as before.
final class StoreImageCache: Sendable {
    private struct Entry {
        let file: StoreSignature.File
        let image: Data
    }

    private let entry = Mutex<Entry?>(nil)
    private let diskReads = Mutex(0)
    static let limit = 64 * 1024 * 1024

    /// The copy, when it was made from exactly this file.
    func image(for file: StoreSignature.File) -> Data? {
        entry.withLock { $0?.file == file ? $0?.image : nil }
    }

    func keep(_ image: Data, for file: StoreSignature.File) {
        diskReads.withLock { $0 += 1 }
        entry.withLock { $0 = image.count <= Self.limit ? Entry(file: file, image: image) : nil }
    }

    func drop() {
        entry.withLock { $0 = nil }
    }

    /// Whole reads of `db` that were kept.
    var reads: Int { diskReads.withLock { $0 } }
}
