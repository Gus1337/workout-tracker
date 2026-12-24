import Foundation

/// The phone's copy of the data: two JSON files. The outbox is precious (it can hold sets that
/// exist nowhere else); the snapshot is a cache that can be downloaded again.
struct Persistence {
    let directory: URL
    private var outboxURL: URL { directory.appending(path: "outbox.json") }
    private var snapshotURL: URL { directory.appending(path: "snapshot.json") }

    init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func loadOutbox() throws -> [Op] {
        guard FileManager.default.fileExists(atPath: outboxURL.path) else { return [] }
        let data = try Data(contentsOf: outboxURL)
        do {
            return try JSONDecoder().decode([SavedOp].self, from: data).compactMap(\.op)
        } catch {
            // Never overwrite sets we failed to read: move the file aside so they can be recovered.
            try FileManager.default.moveItem(at: outboxURL, to: directory.appending(path: "outbox-unreadable-\(UUID().uuidString).json"))
            throw error
        }
    }

    func loadSnapshot() -> Snapshot? {
        (try? Data(contentsOf: snapshotURL)).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    }

    func save(outbox: [Op]) throws { try write(outbox, to: outboxURL) }
    func save(snapshot: Snapshot) throws { try write(snapshot, to: snapshotURL) }

    func clear() throws {
        for url in [outboxURL, snapshotURL] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func write(_ value: some Encodable, to url: URL) throws {
        var options: Data.WritingOptions = .atomic
        #if os(iOS)
        // Readable after the first unlock, so logging still works if the phone locks mid-save.
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try JSONEncoder().encode(value).write(to: url, options: options)
    }
}
