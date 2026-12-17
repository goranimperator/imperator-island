import Foundation

/// Folds a SQLite write ahead log into a copy of its database, in memory.
///
/// SQLite can do this itself, but only with both files in a folder it can write to, and a
/// copy on disk is one that other programs can read. The format is fixed and documented
/// (https://www.sqlite.org/fileformat2.html#walformat): a header, then frames, each one page
/// with its number. A frame counts when its salts match the header and its running checksum
/// is right, and only up to the last frame that ends a transaction.
enum WriteAheadLog {
    private static let headerSize = 32
    private static let frameHeaderSize = 24

    /// The database as it reads with every finished transaction in the log applied.
    static func apply(_ log: Data, to database: Data) -> Data {
        var result = database
        for (page, range) in committedPages(in: log, result: &result) {
            let target = (page - 1) * range.count
            guard target + range.count <= result.count else { continue }
            result.replaceSubrange(target..<target + range.count, with: log[range])
        }
        // Bytes 18 and 19 say that the file needs its log. This copy no longer does, and a
        // database in memory cannot have one.
        if result.count > 19 {
            result[18] = 1
            result[19] = 1
        }
        return result
    }

    /// The newest finished version of each page, and where its bytes are in the log. Sizes
    /// `result` to what the last finished transaction says.
    private static func committedPages(in log: Data, result: inout Data) -> [Int: Range<Int>] {
        guard log.count >= headerSize + frameHeaderSize else { return [:] }
        var finished: [Int: Range<Int>] = [:]
        var size: Int?
        log.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            func word(_ offset: Int) -> UInt32 {
                UInt32(bigEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
            }
            let magic = word(0)
            guard magic & 0xFFFF_FFFE == 0x377F_0682 else { return }
            let bigEndian = magic & 1 == 1
            let pageSize = Int(word(8))
            guard pageSize >= 512, pageSize <= 65_536, pageSize.nonzeroBitCount == 1 else { return }

            var sum: (UInt32, UInt32) = (0, 0)
            func add(_ start: Int, _ length: Int) {
                for offset in stride(from: start, to: start + length, by: 8) {
                    let first = bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
                    let second = bytes.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self)
                    sum.0 = sum.0 &+ (bigEndian ? UInt32(bigEndian: first) : UInt32(littleEndian: first)) &+ sum.1
                    sum.1 = sum.1 &+ (bigEndian ? UInt32(bigEndian: second) : UInt32(littleEndian: second)) &+ sum.0
                }
            }
            add(0, 24)
            guard sum == (word(24), word(28)) else { return }

            var open: [Int: Range<Int>] = [:]
            var frame = headerSize
            while frame + frameHeaderSize + pageSize <= bytes.count {
                // Frames left over from before the log was started again have other salts.
                guard word(frame + 8) == word(16), word(frame + 12) == word(20) else { break }
                let body = frame + frameHeaderSize
                add(frame, 8)
                add(body, pageSize)
                guard sum == (word(frame + 16), word(frame + 20)) else { break }
                let page = Int(word(frame))
                guard page > 0 else { break }
                open[page] = body..<body + pageSize
                let pagesAfterCommit = Int(word(frame + 4))
                if pagesAfterCommit > 0 {
                    finished.merge(open) { $1 }
                    open.removeAll(keepingCapacity: true)
                    size = pagesAfterCommit * pageSize
                }
                frame = body + pageSize
            }
        }
        if let size {
            if result.count > size { result.removeLast(result.count - size) }
            if result.count < size { result.append(Data(count: size - result.count)) }
        }
        return finished
    }
}
