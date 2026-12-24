import Foundation
import Observation

/// Local-first data store.
///
///   snapshot  last full copy of the data pulled from Supabase (on disk)
///   outbox    writes not yet confirmed by Supabase, in order (on disk)
///   view      snapshot with the outbox applied on top; what the UI renders
///
/// A write is on disk before the UI shows it as saved, then sent in order whenever the network
/// allows. Every write is an upsert or delete by id, so sending one twice is always safe.
/// Same design as src/lib/local/store.ts.
@MainActor @Observable
public final class Store {
    public enum Status: Sendable { case idle, syncing, offline }

    /// nil until the first download.
    public private(set) var view: DataView?
    public private(set) var outbox: [Op] = []
    public private(set) var status = Status.idle
    public private(set) var signedOut = false
    /// Why the last download was refused, when it wasn't just a missing connection.
    public private(set) var syncError: String?
    /// Set when saved writes could not be read at launch. The file is kept for recovery.
    public private(set) var loadError: String?

    public var rejected: [Op] { outbox.filter { $0.error != nil } }

    @ObservationIgnored private var snapshot: Snapshot?
    @ObservationIgnored private let backend: any Backend
    @ObservationIgnored private let disk: Persistence
    @ObservationIgnored let now: () -> Date
    @ObservationIgnored private var lastPull: Date?
    @ObservationIgnored private var syncing = false
    @ObservationIgnored private var again = false
    /// Sent writes whose result isn't in the snapshot file yet. They stay in the outbox file until
    /// it is, so a crash in between can't make a set disappear while offline.
    @ObservationIgnored private var settled: [Op] = []
    /// Bumped by clear(), so a sync already in flight can't bring the old data back.
    @ObservationIgnored private var generation = 0

    private static let pullInterval: TimeInterval = 60

    public init(directory: URL, backend: any Backend, now: @escaping () -> Date = { Date() }) throws {
        self.backend = backend
        self.now = now
        disk = try Persistence(directory: directory)
        snapshot = disk.loadSnapshot()
        do {
            outbox = try disk.loadOutbox()
        } catch {
            loadError = "Some unsynced changes could not be read: \(error.localizedDescription)"
        }
        rebuildView()
    }

    private func rebuildView() {
        view = snapshot.map { base in
            var merged = base
            outbox.forEach { merged.apply($0) }
            return DataView(merged)
        }
    }

    // MARK: Writes

    /// Queue a write. When this returns, it is saved on the phone (not necessarily in Supabase).
    /// Does not start a sync; the app calls sync() after user actions.
    func enqueue(_ kind: Op.Kind, _ row: Row) throws {
        let op = Op(kind, row)
        var next = outbox
        // A repeated write to the same row replaces the queued one but keeps its place, so a set
        // is never sent before the session it belongs to.
        if let i = next.firstIndex(where: { $0.row.isSameRow(as: row) }) { next[i] = op } else { next.append(op) }
        try saveOutbox(next)
        outbox = next
        if var merged = view?.data {
            merged.apply(op)
            view = DataView(merged)
        }
    }

    private func saveOutbox(_ ops: [Op]) throws {
        // One entry per row: a newer queued write makes the settled one redundant.
        let kept = settled.filter { s in !ops.contains { $0.row.isSameRow(as: s.row) } }
        try disk.save(outbox: kept + ops)
    }

    /// Drop the writes Supabase refused, going back to its version of those rows.
    public func discardRejected() throws {
        let next = outbox.filter { $0.error == nil }
        try saveOutbox(next)
        outbox = next
        rebuildView()
    }

    /// Wipe local data (on sign-out). Refuses while writes are unsynced.
    public func clear() throws {
        guard outbox.isEmpty else { throw ActionError("\(outbox.count) change(s) not synced yet") }
        try disk.clear()
        generation += 1
        settled = []
        snapshot = nil
        view = nil
        lastPull = nil
    }

    // MARK: Sync

    private var isStale: Bool { lastPull.map { now().timeIntervalSince($0) > Self.pullInterval } ?? true }

    /// Whether a sync would have anything to do.
    public var needsSync: Bool { !outbox.isEmpty || isStale }

    /// Send queued writes, then download if the local copy is old (or `pull` is true).
    /// Safe to call at any time; overlapping calls run one after the other.
    public func sync(pull: Bool = false) async {
        if syncing {
            again = true
            return
        }
        syncing = true
        defer { syncing = false }
        var pull = pull
        repeat {
            again = false
            status = .syncing
            do throws(BackendError) {
                try await syncOnce(pull: pull)
                status = .idle
                signedOut = false
                syncError = nil
            } catch {
                status = .offline
                if error == .signedOut { signedOut = true }
                if case .rejected(let message) = error { syncError = message } else { syncError = nil }
            }
            pull = false
        } while again && status == .idle
    }

    private func syncOnce(pull: Bool) async throws(BackendError) {
        let started = generation
        // A write can depend on one queued after it (a gym created mid-workout, then set on the
        // session queued earlier). It is refused once, so go again while a pass makes progress.
        for _ in 0..<5 {
            let (applied, refused) = try await flush()
            if applied == 0 || refused == 0 { break }
        }
        guard generation == started else { return }
        guard pull || isStale || snapshot == nil else { return }
        let fresh = try await backend.pull()
        guard generation == started else { return }
        snapshot = fresh
        lastPull = now()
        rebuildView()
        saveSnapshot()
    }

    private func flush() async throws(BackendError) -> (applied: Int, refused: Int) {
        var applied = 0, refused = 0
        defer {
            if applied > 0 {
                rebuildView() // only differs if a write was discarded while it was being sent
                saveSnapshot()
            }
        }
        for token in outbox.map(\.token) {
            // Skip writes replaced or discarded while an earlier one was being sent.
            guard let op = outbox.first(where: { $0.token == token }) else { continue }
            do {
                try await backend.send(op)
                applied += 1
                snapshot?.apply(op)
                settled.removeAll { $0.row.isSameRow(as: op.row) }
                settled.append(op)
                outbox.removeAll { $0.token == token } // a newer write to the row has its own token
            } catch .rejected(let message) {
                refused += 1
                if let i = outbox.firstIndex(where: { $0.token == token }) {
                    outbox[i].attempts += 1
                    outbox[i].error = message
                }
            }
        }
        if refused > 0 { try? saveOutbox(outbox) }
        return (applied, refused)
    }

    /// If saving fails, the outbox file still holds the sent writes; they are simply sent again.
    private func saveSnapshot() {
        guard let snapshot else { return }
        do {
            try disk.save(snapshot: snapshot)
            try disk.save(outbox: outbox)
            settled = []
        } catch {}
    }
}

/// A problem to show the user as is.
public struct ActionError: LocalizedError, Equatable {
    public let message: String
    init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
