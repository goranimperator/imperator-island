import Foundation
import Synchronization
import Testing
@testable import IslandCore

@Suite("Store file watcher", .timeLimit(.minutes(1)))
struct StoreFileWatcherTests {
    /// Collects what the watcher reports and waits for it.
    private final class Changes: Sendable {
        private let seen = Mutex<[StoreFileWatcher.Change]>([])
        func add(_ change: StoreFileWatcher.Change) { seen.withLock { $0.append(change) } }
        var all: [StoreFileWatcher.Change] { seen.withLock { $0 } }

        /// True as soon as something is reported after `action`, false when the time is up.
        func arrive(within milliseconds: Int = 2000, after action: () throws -> Void) async throws -> Bool {
            try await Task.sleep(for: .milliseconds(100))
            seen.withLock { $0.removeAll() }
            try action()
            for _ in 0..<(milliseconds / 10) {
                if !all.isEmpty { return true }
                try await Task.sleep(for: .milliseconds(10))
            }
            return false
        }
    }

    private let store: WriteAheadLogStore
    private let queue = DispatchQueue(label: "store-file-watcher-tests")
    private let changes = Changes()
    private let watcher: StoreFileWatcher

    init() throws {
        store = try WriteAheadLogStore()
        let changes = changes
        watcher = StoreFileWatcher(databaseURL: store.url, queue: queue) { changes.add($0) }
        queue.sync { watcher.start() }
    }

    /// A new file is opened when the folder reports it, which can be an event after the first.
    private func opensEveryFile(_ watcher: StoreFileWatcher) async throws -> Bool {
        for _ in 0..<200 {
            if queue.sync(execute: { watcher.seesEveryWrite }) { return true }
            try await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    @Test("A new row is reported while it is only in the write ahead log")
    func rowInTheLogIsReported() async throws {
        let before = try FileManager.default.attributesOfItem(atPath: store.url.path)[.modificationDate] as? Date
        #expect(try await changes.arrive { try store.insert(1...1) })
        let after = try FileManager.default.attributesOfItem(atPath: store.url.path)[.modificationDate] as? Date
        #expect(before == after, "the row went to the log, so watching the database file alone misses it")
    }

    @Test("Rows are still reported after the log was emptied")
    func rowAfterACheckpointIsReported() async throws {
        try store.insert(1...3)
        try store.checkpoint()
        #expect(try await changes.arrive { try store.insert(4...4) })
    }

    @Test("A replaced store is followed to the new files")
    func replacedStoreIsFollowed() async throws {
        let replaced = try await changes.arrive {
            store.close()
            for name in ["db", "db-wal", "db-shm"] {
                try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(name))
            }
            try store.open()
            try store.exec("CREATE TABLE record (rec_id INTEGER PRIMARY KEY, app_id INTEGER, data BLOB, delivered_date REAL, presented INTEGER)")
        }
        #expect(replaced)
        #expect(try await opensEveryFile(watcher))
        #expect(try await changes.arrive { try store.insert(1...1) })
    }

    @Test("A file that was replaced in one step is opened again")
    func fileReplacedInOneStep() async throws {
        let log = URL(fileURLWithPath: store.url.path + "-wal")
        let new = store.folder.appendingPathComponent("new")
        try Data([1]).write(to: new)
        #expect(try await changes.arrive { try #require(rename(new.path, log.path) == 0) })
        #expect(try await changes.arrive {
            let handle = try FileHandle(forWritingTo: log)
            try handle.write(contentsOf: Data([2]))
            try handle.close()
        })
    }

    @Test("A store that appears later is picked up")
    func storeThatAppearsLater() async throws {
        let empty = store.folder.appendingPathComponent("later", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        let late = Changes()
        let watcher = StoreFileWatcher(databaseURL: empty.appendingPathComponent("db"), queue: queue) { late.add($0) }
        queue.sync { watcher.start() }
        #expect(!queue.sync { watcher.seesEveryWrite })
        #expect(try await late.arrive {
            try Data([1]).write(to: empty.appendingPathComponent("db"))
            try Data([1]).write(to: empty.appendingPathComponent("db-wal"))
        })
        #expect(try await opensEveryFile(watcher))
        queue.sync { watcher.stop() }
    }

    @Test("A folder that was moved away is reported as replaced")
    func movedFolderIsReported() async throws {
        let moved = store.folder.appendingPathExtension("moved")
        defer { try? FileManager.default.removeItem(at: moved) }
        #expect(try await changes.arrive { try FileManager.default.moveItem(at: store.folder, to: moved) })
        #expect(changes.all.contains(.folderReplaced))
        #expect(!queue.sync { watcher.seesEveryWrite })
    }

    @Test("A store whose parent folder was moved is opened again at the path")
    func movedParentIsReopened() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent("watcher-parent-\(UUID().uuidString)", isDirectory: true)
        let parent = root.appendingPathComponent("group", isDirectory: true)
        let folder = parent.appendingPathComponent("db2", isDirectory: true)
        let url = folder.appendingPathComponent("db")
        let log = folder.appendingPathComponent("db-wal")
        defer { try? manager.removeItem(at: root) }
        func makeStore() throws {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in [url, log] { try Data("x".utf8).write(to: file) }
        }
        try makeStore()
        let changes = changes
        let moved = StoreFileWatcher(databaseURL: url, queue: queue) { changes.add($0) }
        queue.sync { moved.start() }
        defer { queue.sync { moved.stop() } }

        try manager.moveItem(at: parent, to: root.appendingPathComponent("old"))
        try makeStore()
        queue.sync { moved.start() }
        #expect(try await changes.arrive {
            let handle = try FileHandle(forWritingTo: log)
            try handle.write(contentsOf: Data("row".utf8))
            try handle.close()
        })
        // Only the folder reports this one, so it fails while the old folder is still open.
        #expect(try await changes.arrive {
            try manager.removeItem(at: log)
            try Data("new".utf8).write(to: log)
            try Data("other".utf8).write(to: folder.appendingPathComponent("db-shm"))
        })
        #expect(try await opensEveryFile(moved))
        #expect(try await changes.arrive {
            let handle = try FileHandle(forWritingTo: log)
            try handle.write(contentsOf: Data("row".utf8))
            try handle.close()
        })
    }

    @Test("Other files in the folder are not reported")
    func otherFilesAreNotReported() async throws {
        #expect(try await !changes.arrive(within: 400) {
            try Data([1]).write(to: store.folder.appendingPathComponent("something-else"))
        })
    }

    @Test("A watcher that goes away while a write is being reported does no harm")
    func releasedDuringAnEvent() {
        let url = store.url
        // Several at once on the same file, so that a write comes at any moment of a watcher's
        // life. One at a time seldom meets its end.
        DispatchQueue.concurrentPerform(iterations: 8) { _ in
            do {
                let log = try FileHandle(forWritingTo: URL(fileURLWithPath: url.path + "-wal"))
                let queue = DispatchQueue(label: "short")
                for _ in 0..<500 {
                    let short = StoreFileWatcher(databaseURL: url, queue: queue) { _ in }
                    queue.sync { short.start() }
                    try log.write(contentsOf: Data([1]))
                }
                queue.sync {}
                try log.close()
            } catch {
                Issue.record(error)
            }
        }
    }

    @Test("Nothing is reported after a stop")
    func stopIsQuiet() async throws {
        queue.sync { watcher.stop() }
        #expect(try await !changes.arrive(within: 400) { try store.insert(1...1) })
        #expect(!queue.sync { watcher.seesEveryWrite })
    }
}
