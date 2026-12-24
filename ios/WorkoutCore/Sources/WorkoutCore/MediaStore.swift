import Foundation

/// Exercise pictures, downloaded when first needed and then kept on the phone.
public actor MediaStore {
    public enum Kind: Sendable, CaseIterable { case still, clip }
    public typealias Download = @Sendable (_ path: String) async throws(BackendError) -> Data

    private let directory: URL
    private let download: Download
    private var running: [String: Task<Result<Data, BackendError>, Never>] = [:]
    /// Bumped by clear(), so a download already in flight isn't saved after signing out.
    private var generation = 0

    public init(directory: URL, download: @escaping Download) {
        self.directory = directory
        self.download = download
    }

    /// nil when there is no such picture, or it isn't on the phone and there is no connection.
    public func data(_ kind: Kind, of catalogueId: String) async -> Data? { try? await load(kind, catalogueId) }

    /// Get every picture of these entries onto the phone, so they show in a gym without signal.
    /// Returns false if the connection failed before all were checked.
    public func keepOffline(_ catalogueIds: [String]) async -> Bool {
        for id in catalogueIds {
            for kind in Kind.allCases {
                do {
                    _ = try await load(kind, id)
                } catch .rejected {
                    continue // no such picture
                } catch {
                    return false
                }
            }
        }
        return true
    }

    /// Remove all pictures from the phone (on sign-out).
    public func clear() {
        generation += 1
        running = [:]
        try? FileManager.default.removeItem(at: directory)
    }

    private func load(_ kind: Kind, _ id: String) async throws(BackendError) -> Data {
        let path = kind == .still ? "still/\(id).jpg" : "clip/\(id).gif"
        let file = directory.appending(path: path)
        if let saved = try? Data(contentsOf: file) { return saved }
        if let task = running[path] { return try await task.value.get() }
        let started = generation
        let task = Task { [download] () -> Result<Data, BackendError> in
            do throws(BackendError) { return .success(try await download(path)) } catch { return .failure(error) }
        }
        running[path] = task
        let result = await task.value
        if generation == started {
            running[path] = nil
            if case .success(let data) = result { save(data, to: file) }
        }
        return try result.get()
    }

    /// If it can't be saved, the picture still shows and is downloaded again next time.
    private func save(_ data: Data, to file: URL) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var root = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true // can be downloaded again
        try? root.setResourceValues(values)
        try? data.write(to: file, options: .atomic)
    }
}
