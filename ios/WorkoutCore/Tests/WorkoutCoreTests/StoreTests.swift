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
            if let r = s.routineId, !data.routines.contains(where: { $0.id == r }) { return "foreign key routine" }
        case .setLog(let l):
            if !data.sessions.contains(where: { $0.id == l.sessionId }) { return "foreign key session" }
            if data.setLogs.contains(where: { $0.id != l.id && $0.sessionId == l.sessionId && $0.exerciseId == l.exerciseId && $0.setNumber == l.setNumber }) { return "duplicate set" }
        case .sessionExercise(let r):
            if !data.sessions.contains(where: { $0.id == r.sessionId }) { return "foreign key session" }
        case .routineExercise(let r):
            if !data.routines.contains(where: { $0.id == r.routineId }) { return "foreign key routine" }
        case .scheduleEntry(let r):
            if let id = r.routineId, !data.routines.contains(where: { $0.id == id }) { return "foreign key routine" }
        default: break
        }
        return nil
    }
}

@MainActor @Suite struct StoreTests {
    let backend = FakeBackend(fixture())
    let directory = FileManager.default.temporaryDirectory.appending(path: "WorkoutCoreTests-\(UUID().uuidString)")

    /// A phone with the data downloaded. The same directory again is the same phone, relaunched.
    private func phone(_ name: String = "a") async throws -> Store {
        let store = try relaunch(name)
        await store.sync()
        return store
    }
    private func relaunch(_ name: String = "a") throws -> Store { try Store(directory: directory.appending(path: name), backend: backend) }

    private func log(_ store: Store, n: Int = 1, kg: Double = 60, reps: Int = 8) throws {
        let id = try store.view?.openWorkout(ofRoutine: "low", at: store.now())?.id ?? store.startRoutine("low")
        try store.logSet(sessionId: id, exerciseId: "bench", setNumber: n, weightKg: kg, reps: reps)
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
        #expect(again.outbox.count == 3)

        backend.failure = nil
        await again.sync()
        #expect(again.outbox.isEmpty)
        #expect(backend.sent.map(\.row.table) == ["sessions", "session_exercises", "set_logs"])
        #expect(try relaunch().outbox.isEmpty)
        #expect(try relaunch().view?.lastSets("bench").first?.weightKg == 60)
    }

    @Test func correctingASetReplacesTheQueuedOne() async throws {
        let store = try await phone()
        try log(store, kg: 60)
        try log(store, kg: 62.5)
        #expect(store.outbox.count == 3)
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
        #expect(store.outbox.count == 3)
    }

    @Test func overlappingSyncsRunAgainInsteadOfTogether() async throws {
        let store = try await phone()
        try log(store, n: 1)
        async let first: Void = store.sync()
        async let second: Void = store.sync()
        _ = await (first, second)
        #expect(backend.sent.count == 3)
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
        #expect(store.outbox.count == 3)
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

    // MARK: Routines

    /// Changing a routine must not rewrite history.
    @Test func aWorkoutKeepsTheTargetsItWasStartedWith() async throws {
        let store = try await phone()
        try log(store)
        let id = try #require(store.view?.openWorkout(ofRoutine: "low", at: .now)?.id)
        var item = try #require(store.view?.exercises(of: "low").first)
        item.targetSets = 8
        try store.updateTargets(item)
        try store.addExercise("curl", toRoutine: "low")
        #expect(store.view?.entries(ofRoutine: "low").map(\.targetSets) == [8, 3])
        #expect(store.view?.entries(of: id).map(\.exerciseId) == ["squat", "bench"])
        #expect(store.view?.entries(of: id).first?.targetSets == 4)
        await store.sync()
        #expect(store.outbox.isEmpty)
    }

    @Test func buildingARoutineOfflineSyncsInOrder() async throws {
        let store = try await phone()
        backend.failure = .unavailable
        let id = try store.addRoutine(named: " Arms ")
        for e in ["bench", "curl", "press"] { try store.addExercise(e, toRoutine: id) }
        try store.moveExercises(from: [2], to: 0, inRoutine: id)
        try store.removeFromRoutine(try #require(store.view?.exercises(of: id)[1]))
        try store.setRoutine(id, onWeekday: 6)
        backend.failure = nil
        await store.sync()
        #expect(store.outbox.isEmpty)
        let v = DataView(backend.data)
        #expect(v.routines.map(\.name) == ["Upper", "Lower", "Arms"])
        #expect(v.exercises(of: id).map(\.exerciseId) == ["press", "curl"])
        #expect(v.exercises(of: id).map(\.position) == [1, 2])
        #expect(v.weekPlan[6]?.id == id)
    }

    @Test func routineNamesMustBeUnique() async throws {
        let store = try await phone()
        #expect(throws: ActionError.self) { try store.addRoutine(named: "  ") }
        #expect(throws: ActionError.self) { try store.addRoutine(named: "upper") }
        #expect(store.outbox.isEmpty)
    }

    @Test func duplicatingARoutineCopiesItsExercises() async throws {
        let store = try await phone()
        let upper = try #require(store.view?.routine["up"])
        let first = try store.duplicateRoutine(upper)
        try store.duplicateRoutine(upper)
        #expect(store.view?.routines.map(\.name) == ["Upper", "Lower", "Upper copy", "Upper copy 2"])
        #expect(store.view?.exercises(of: first).map(\.exerciseId) == ["bench"])
        #expect(store.view?.exercises(of: "up").count == 1)
    }

    @Test func archivingARoutineTakesItOffTheScheduleButKeepsItsWorkouts() async throws {
        let store = try await phone()
        for id in ["up", "low", "up"] { try store.addToRotation(id) }
        try store.setArchived(true, try #require(store.view?.routine["up"]))
        #expect(store.view?.weekPlan.keys.sorted() == [4])
        #expect(store.view?.rotationEntries.map(\.position) == [1])
        #expect(store.view?.session["upper"].map { store.view!.name(of: $0) } == "Upper")
        try store.setArchived(false, try #require(store.view?.routine["up"]))
        #expect(store.view?.routines.map(\.name) == ["Lower", "Upper"])
        await store.sync()
        #expect(store.outbox.isEmpty)
    }

    // MARK: Schedule

    @Test func switchingTheModeKeepsBothSetups() async throws {
        let store = try await phone()
        try store.addToRotation("low")
        try store.setScheduleMode(.rotation)
        #expect(store.view?.scheduledRoutines.map(\.id) == ["low"])
        try store.setScheduleMode(.week)
        #expect(store.view?.scheduledRoutines.map(\.id) == ["up", "low"])
    }

    @Test func settingAWeekdayReplacesEveryEntryForIt() async throws {
        backend.data.schedule.append(ScheduleEntry(id: "tue2", kind: .week, position: 2, routineId: "low")) // from another device
        let store = try await phone()
        try store.setRoutine("low", onWeekday: 2)
        #expect(store.view?.data.schedule.filter { $0.position == 2 }.map(\.routineId) == ["low"])
        try store.setRoutine(nil, onWeekday: 2)
        #expect(store.view?.weekPlan.keys.sorted() == [4])
        await store.sync()
        #expect(store.outbox.isEmpty && backend.data.schedule.map(\.id) == ["thu"])
    }

    /// Without this, a removed place would let workouts of finished rounds count again.
    @Test func editingTheLoopKeepsTheRoundInProgress() async throws {
        var time = Timestamp.date("2026-12-10T10:00:00Z")!
        let store = try Store(directory: directory, backend: backend, now: { time })
        await store.sync()
        func train(_ routine: String) throws {
            time += 86400
            try store.logSet(sessionId: try store.startRoutine(routine), exerciseId: "bench", setNumber: 1, weightKg: 60, reps: 8)
        }
        func done() -> [Bool]? { store.view?.rotation.places.map { $0.doneBy != nil } }

        try store.addToRotation("up")
        #expect(done() == [false]) // the workout of 1 December was before the rotation existed
        try store.addToRotation("low")
        for r in ["up", "low", "up"] { try train(r) } // one round and a bit
        #expect(done() == [true, false])
        try store.addToRotation("up")
        #expect(done() == [true, false, false])
        try store.moveRotation(from: [1], to: 0)
        #expect(done() == [false, true, false])
        try store.removeFromRotation(try #require(store.view?.rotationEntries.first))
        #expect(done() == [true, false])
        time += 60
        try store.restartRotation()
        #expect(done() == [false, false])
    }

    @Test func settingsKeepEachOther() async throws {
        let store = try await phone()
        try store.setWorkoutsPerWeek(20)
        try store.setScheduleMode(.rotation)
        try store.setDefaultRest(90)
        #expect(store.view?.data.settings == Settings(restSeconds: 90, scheduleMode: .rotation, rotationPerWeek: 14))
    }

    // MARK: Library

    @Test func exerciseNamesMustBeUniquePerVariant() async throws {
        let store = try await phone()
        #expect(throws: ActionError.self) { try store.saveExercise(Exercise(name: " BENCH ")) }
        #expect(throws: ActionError.self) { try store.saveExercise(Exercise(name: "  ")) }
        try store.saveExercise(Exercise(name: "bench", variant: "Smith"))
        #expect(store.view?.data.exercises.count == 5)
    }

    @Test func deletingAGymClearsItEverywhere() async throws {
        let store = try await phone()
        let gym = Gym(name: "PureGym")
        try store.saveGym(gym)
        try store.setGym(gym.id, ofSession: "upper")
        try store.deleteGym(gym)
        await store.sync()
        #expect(store.outbox.isEmpty)
        #expect(backend.data.gyms.isEmpty)
        #expect(backend.data.sessions.allSatisfy { $0.gymId == nil })
    }
}
