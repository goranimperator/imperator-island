import Foundation

/// Keeps the island's waiting items on disk so a restart does not swallow requests
/// that never got their turn.
enum QueueStore {
    private static var fileURL: URL {
        AppPaths.supportDirectory.appendingPathComponent("queue.json")
    }

    static func load() -> [IslandModel.Item] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([IslandModel.Item].self, from: data)) ?? []
    }

    static func save(_ items: [IslandModel.Item]) {
        AppPaths.ensureSupportDirectory()
        guard !items.isEmpty else {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
