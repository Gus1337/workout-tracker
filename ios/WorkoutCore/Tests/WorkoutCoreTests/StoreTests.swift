import Foundation
import Testing
@testable import WorkoutCore

/// An in-memory Supabase that enforces the constraints sync has to cope with.
@MainActor final class FakeBackend: Backend {
    var data: Snapshot
    var sent: [Op] = []
    var pulls = 0
    var failure: BackendError?
    /// Runs while a request is "on the network".
    var during: (@MainActor (Op) -> Void)?
    var duringPull: (@MainActor () -> Void)?

    init(_ data: Snapshot) { self.data = data }

    func send(_ op: Op) async throws(BackendError) {
        if let failure { throw failure }
        during?(op)
        await Task.yield()
        if op.kind == .upsert, let problem = violation(op.row) { throw .rejected(problem) }
        data.apply(op)
        sent.append(op)
    }

    func pull() async throws(BackendError) -> Snapshot {
        if let failure { throw failure }
        pulls += 1
        let result = data
        duringPull?()
        await Task.yield()
        return result
    }

    private func violation(_ row: Row) -> String? {
        switch row {
        case .session(let s):
            if let g = s.gymId, !data.gyms.contains(where: { $0.id == g }) { return "foreign key gym" }
            if let d = s.workoutDayId, data.sessions.contains(where: { $0.id != s.id && $0.workoutDayId == d && $0.week == s.week }) { return "duplicate slot" }
        case .setLog(let l):
            if !data.sessions.contains(where: { $0.id == l.sessionId }) { return "foreign key session" }
            if data.setLogs.contains(where: { $0.id != l.id && $0.sessionId == l.sessionId && $0.exerciseId == l.exerciseId && $0.setNumber == l.setNumber }) { return "duplicate set" }
        case .sessionExercise(let r):
            if !data.sessions.contains(where: { $0.id == r.sessionId }) { return "foreign key session" }
        case .dayExercise(let r):
            if !data.workoutDays.contains(where: { $0.id == r.workoutDayId }) { return "foreign key day" }
        case .mesocycle(let m):
            if m.status == .active, data.mesocycles.contains(where: { $0.id != m.id && $0.status == .active }) { return "two active" }
        default: break
        }
        return nil
    }
}

@MainActor @Suite struct StoreTests {
    let backend = FakeBackend(fixture())
    let directory = FileManager.default.temporaryDirectory.appending(path: "WorkoutCoreTests-\(UUID().uuidString)")
    var day2: WorkoutDay { WorkoutDay(id: "d2", mesocycleId: "m1", position: 2, name: "Lower") }

    /// A phone with the data downloaded. The same directory again is the same phone, relaunched.
    private func phone(_ name: String = "a") async throws -> Store {
        let store = try relaunch(name)
        await store.sync()
        return store
    }
    private func relaunch(_ name: String = "a") throws -> Store { try Store(directory: directory.appending(path: name), backend: backend) }

    private func log(_ store: Store, n: Int = 1, kg: Double = 60, reps: Int = 8) throws {
        try store.logSet(day: day2, week: 1, draft: .init(), exerciseId: "bench", setNumber: n, weightKg: kg, reps: reps)
    }

    // MARK: Logging offline

    @Test func offlineSetsSurviveARelaunchAndSyncLater() async throws {
        let store = try await phone()
        backend.failure = .unavailable
        try log(store)
        await store.sync()
        #expect(store.status == .offline)

        let again = try relaunch()
        #expect(again.view?.lastSets("bench").first?.weightKg == 60)
        #expect(again.outbox.count == 2)

        backend.failure = nil
        await again.sync()
        #expect(again.outbox.isEmpty)
        #expect(backend.sent.map(\.row.table) == ["sessions", "set_logs"])
        #expect(try relaunch().outbox.isEmpty)
        #expect(try relaunch().view?.lastSets("bench").first?.weightKg == 60)
    }

    @Test func correctingASetReplacesTheQueuedOne() async throws {
        let store = try await phone()
        try log(store, kg: 60)
        try log(store, kg: 62.5)
        #expect(store.outbox.count == 2)
        await store.sync()
        #expect(backend.data.setLogs.filter { $0.setNumber == 1 && $0.weightKg == 62.5 }.count == 1)
        #expect(store.rejected.isEmpty)
    }

    @Test func aDeletedSetCanBeLoggedAgain() async throws {
        let store = try await phone()
        try log(store)
        await store.sync()
        let logged = try #require(store.view?.lastSets("bench").first)
        try store.deleteSet(logged)
        try log(store, kg: 70)
        await store.sync()
        #expect(store.outbox.isEmpty)
        #expect(store.view?.lastSets("bench").map(\.weightKg) == [70])
    }

    @Test func twoPhonesLoggingTheSameDayOfflineMerge() async throws {
        let a = try await phone("a"), b = try await phone("b")
        try log(a, n: 1, kg: 60)
        try log(b, n: 1, kg: 65)
        try log(b, n: 2, kg: 65)
        await a.sync()
        await b.sync()
        #expect(a.rejected.isEmpty && b.rejected.isEmpty)
        #expect(backend.data.sessions.filter { $0.workoutDayId == "d2" }.count == 1)
        await a.sync(pull: true)
        #expect(a.view?.lastSets("bench").map(\.weightKg) == [65, 65])
    }

    @Test func aSetJoinsASessionThatAlreadyExistsUnderAnotherId() async throws {
        backend.data.sessions.append(Session(id: "old-random-id", mesocycleId: "m1", workoutDayId: "d2", week: 1))
        let store = try await phone()
        try log(store)
        await store.sync()
        #expect(store.outbox.isEmpty)
        #expect(backend.data.setLogs.last?.sessionId == "old-random-id")
    }

    // MARK: Sync engine

    @Test func aWriteMadeWhileItsRowIsBeingSentIsNotLost() async throws {
        let store = try await phone()
        try log(store, kg: 60)
        var edited = false
        backend.during = { op in
            guard case .setLog = op.row, !edited else { return }
            edited = true
            try! self.log(store, kg: 80)
        }
        await store.sync()
        #expect(store.view?.lastSets("bench").first?.weightKg == 80)
        #expect(store.outbox.count == 1)
        #expect(try relaunch().outbox.count == 1) // one entry per row on disk
        await store.sync()
        #expect(backend.data.setLogs.last?.weightKg == 80)
        #expect(store.outbox.isEmpty)
    }

    @Test func aSetLoggedDuringADownloadStaysVisible() async throws {
        let store = try await phone()
        backend.duringPull = { try! self.log(store) }
        await store.sync(pull: true)
        #expect(store.view?.lastSets("bench").first?.weightKg == 60)
        #expect(store.outbox.count == 2)
    }

    @Test func overlappingSyncsRunAgainInsteadOfTogether() async throws {
        let store = try await phone()
        try log(store, n: 1)
        async let first: Void = store.sync()
        async let second: Void = store.sync()
        _ = await (first, second)
        #expect(backend.sent.count == 2)
        #expect(store.outbox.isEmpty)
    }

    @Test func aGymCreatedAfterTheSessionIsQueuedStillSyncs() async throws {
        let store = try await phone()
        let id = try store.startFreestyle()
        let gym = Gym(name: " PureGym ")
        try store.saveGym(gym)
        try store.setGym(gym.id, ofSession: id) // keeps the session ahead of the gym in the queue
        await store.sync()
        #expect(store.outbox.isEmpty)
        #expect(backend.data.sessions.last?.gymId == gym.id)
        #expect(backend.data.gyms.map(\.name) == ["PureGym"])
    }

    @Test func rejectedWritesStayUntilDiscarded() async throws {
        let store = try await phone()
        try store.enqueue(.upsert, .setLog(set("no-such-session", "bench", 200, 1)))
        await store.sync()
        #expect(store.status == .idle)
        #expect(store.rejected.map(\.error) == ["foreign key session"])
        #expect(try relaunch().rejected.count == 1)
        #expect(throws: ActionError.self) { try store.clear() }

        try store.discardRejected()
        #expect(store.outbox.isEmpty)
        #expect(store.view?.data.setLogs.contains { $0.weightKg == 200 } == false)
        #expect(try relaunch().outbox.isEmpty)
    }

    @Test func aRejectedWriteDoesNotBlockTheOnesBehindIt() async throws {
        let store = try await phone()
        try store.enqueue(.upsert, .setLog(set("no-such-session", "bench", 200, 1)))
        try log(store)
        await store.sync()
        #expect(store.outbox.count == 1)
        #expect(backend.data.setLogs.last?.weightKg == 60)
    }

    @Test func signedOutKeepsUnsyncedSets() async throws {
        let store = try await phone()
        try log(store)
        backend.failure = .signedOut
        await store.sync()
        #expect(store.signedOut)
        #expect(store.outbox.count == 2)
        backend.failure = nil
        await store.sync()
        #expect(!store.signedOut)
        #expect(store.outbox.isEmpty)
    }

    @Test func clearingDuringADownloadDoesNotBringDataBack() async throws {
        let store = try await phone()
        backend.duringPull = { try! store.clear() }
        await store.sync(pull: true)
        #expect(store.view == nil)
        #expect(try relaunch().view == nil)
    }

    @Test func downloadsOnlyWhenTheCopyIsOld() async throws {
        var time = Date(timeIntervalSince1970: 1_800_000_000)
        let store = try Store(directory: directory, backend: backend, now: { time })
        await store.sync()
        await store.sync()
        #expect(backend.pulls == 1)
        time += 61
        await store.sync()
        #expect(backend.pulls == 2)
    }

    @Test func anUnreadableOutboxIsKeptNotOverwritten() async throws {
        _ = try await phone()
        let folder = directory.appending(path: "a")
        try Data("broken".utf8).write(to: folder.appending(path: "outbox.json"))
        let store = try relaunch()
        #expect(store.loadError != nil)
        try log(store)
        let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("outbox-unreadable") }
        #expect(kept.count == 1)
    }

    // MARK: Actions

    @Test func discardingAFreestyleWorkoutRemovesEverything() async throws {
        let store = try await phone()
        let before = backend.data
        let id = try store.startFreestyle()
        try store.addExercise("curl", toSession: id)
        try store.logSet(sessionId: id, exerciseId: "curl", setNumber: 1, weightKg: 20, reps: 10)
        await store.sync()
        #expect(backend.data != before)
        try store.discardSession(id)
        await store.sync()
        #expect(store.outbox.isEmpty)
        #expect(backend.data == before)
    }

    @Test func freestyleExercisesCanBeReorderedAndRemoved() async throws {
        let store = try await phone()
        let id = try store.startFreestyle()
        for e in ["bench", "curl", "press"] { try store.addExercise(e, toSession: id) }
        try store.moveExercises(from: [2], to: 0, inSession: id)
        #expect(store.view?.entries(of: id).map(\.exerciseId) == ["press", "bench", "curl"])
        try store.moveExercises(from: [0], to: 3, inSession: id)
        #expect(store.view?.entries(of: id).map(\.exerciseId) == ["bench", "curl", "press"])
        try store.removeExercise("curl", fromSession: id)
        #expect(store.view?.entries(of: id).compactMap(\.row?.position) == [1, 2])
        await store.sync()
        #expect(store.outbox.isEmpty)
    }

    @Test func theNextMesocycleCopiesThePlan() async throws {
        let store = try await phone()
        let next = try store.startNextMesocycle(from: backend.data.mesocycles[0])
        await store.sync()
        #expect(store.outbox.isEmpty)
        let v = try #require(store.view)
        #expect(v.activeMesocycle?.id == next.id)
        #expect(v.days(of: next.id).map(\.name) == ["Upper", "Lower"])
        #expect(v.days(of: next.id).flatMap { v.plan(of: $0.id) }.map(\.exerciseId) == ["bench"])
        #expect(v.nextSlot?.week == 1)
        #expect(throws: ActionError.self) { try store.startNextMesocycle(from: fixture().mesocycles[0]) }
    }

    @Test func exerciseNamesMustBeUniquePerVariant() async throws {
        let store = try await phone()
        #expect(throws: ActionError.self) { try store.saveExercise(Exercise(name: " BENCH ")) }
        #expect(throws: ActionError.self) { try store.saveExercise(Exercise(name: "  ")) }
        try store.saveExercise(Exercise(name: "bench", variant: "Smith"))
        #expect(store.view?.data.exercises.count == 4)
    }

    @Test func deletingAGymClearsItEverywhere() async throws {
        let store = try await phone()
        let gym = Gym(name: "PureGym")
        try store.saveGym(gym)
        try store.setGym(gym.id, ofSession: "planned")
        try store.deleteGym(gym)
        await store.sync()
        #expect(store.outbox.isEmpty)
        #expect(backend.data.gyms.isEmpty)
        #expect(backend.data.sessions.allSatisfy { $0.gymId == nil })
    }
}
