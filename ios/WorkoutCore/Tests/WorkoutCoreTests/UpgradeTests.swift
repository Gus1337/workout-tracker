import Foundation
import Testing
@testable import WorkoutCore

/// Files written by the last app version with mesocycles. Sets in the outbox may exist nowhere
/// else, so the first launch after an update has to read and send them.
@MainActor @Suite struct UpgradeTests {
    private let snapshot = #"""
    {"workoutDays":[{"position":1,"mesocycle_id":"m1","id":"d1","name":"Upper"},{"position":2,"mesocycle_id":"m1","id":"d2","name":"Lower"}],
     "gyms":[{"id":"g","name":"City"}],
     "sessions":[{"week":1,"started_at":"2026-12-01T10:00:00Z","workout_day_id":"d1","gym_id":null,"id":"planned","mesocycle_id":"m1","finished_at":"2026-12-01T11:00:00Z"},{"finished_at":"2026-12-03T11:00:00Z","workout_day_id":null,"mesocycle_id":"m1","week":1,"gym_id":null,"id":"freeMeso","started_at":"2026-12-03T10:00:00Z"},{"week":null,"id":"freeSolo","finished_at":"2026-12-05T11:00:00Z","started_at":"2026-12-05T10:00:00Z","workout_day_id":null,"mesocycle_id":null,"gym_id":null}],
     "mesocycles":[{"number":1,"status":"active","started_at":null,"id":"m1","weeks":4}],
     "sessionExercises":[],
     "dayExercises":[{"exercise_id":"bench","workout_day_id":"d1","rep_max":8,"id":"de1","target_sets":3,"position":1,"rep_min":5}],
     "settings":{"rest_seconds":90},
     "setLogs":[{"id":"planned-bench-1","weight_kg":100,"exercise_id":"bench","set_number":1,"reps":5,"session_id":"planned","logged_at":null},{"exercise_id":"bench","logged_at":null,"id":"freeMeso-bench-1","set_number":1,"weight_kg":102.5,"session_id":"freeMeso","reps":5},{"exercise_id":"curl","id":"freeMeso-curl-1","logged_at":null,"session_id":"freeMeso","weight_kg":20,"set_number":1,"reps":10},{"set_number":1,"session_id":"freeSolo","reps":3,"weight_kg":105,"logged_at":null,"exercise_id":"bench","id":"freeSolo-bench-1"}],
     "exercises":[{"primary_muscle":"Chest","weight_step":2.5,"catalogue_id":null,"name":"bench","id":"bench","gym_id":null,"archived":false,"variant":"","secondary_muscle":null,"rest_seconds":null}]}
    """#

    /// A set of a planned day, new targets, another default rest, and starting a new mesocycle.
    private let outbox = #"""
    [
     {"kind":"upsert","token":"5826A955-D82A-4AE5-B0B5-023E360C8205","attempts":0,"row":{"session":{"_0":{"started_at":"2026-12-24T14:16:02.075Z","workout_day_id":"d2","finished_at":null,"week":1,"mesocycle_id":"m1","gym_id":null,"id":"febd0a53-b159-54ef-b98e-ec81fbb87a2f"}}}},
     {"kind":"upsert","token":"E19DBA57-5973-45D6-98A7-71CBB414995D","attempts":0,"row":{"setLog":{"_0":{"logged_at":"2026-12-24T14:16:02.078Z","session_id":"febd0a53-b159-54ef-b98e-ec81fbb87a2f","exercise_id":"bench","set_number":1,"id":"6b5e7163-26c2-5855-b2b6-02345ce45c1c","weight_kg":60,"reps":8}}}},
     {"kind":"upsert","token":"9925492C-5B96-4528-B42A-8B35F0F2E607","attempts":0,"row":{"dayExercise":{"_0":{"workout_day_id":"d1","target_sets":5,"rep_min":5,"position":1,"rep_max":8,"exercise_id":"bench","id":"de1"}}}},
     {"kind":"upsert","token":"818CE13B-A7B8-43E9-94BD-2AE2AA62549A","attempts":0,"row":{"settings":{"_0":{"rest_seconds":75}}}},
     {"kind":"upsert","token":"1C59FC20-A05E-4386-ACC8-FED59A753B04","attempts":0,"row":{"mesocycle":{"_0":{"status":"done","number":1,"id":"m1","weeks":4,"started_at":null}}}},
     {"kind":"upsert","token":"91FBF957-5B95-42E2-8FD3-63356C1DA77C","attempts":0,"row":{"workoutDay":{"_0":{"position":1,"name":"Upper","mesocycle_id":"37e46e63-6306-49e5-8685-0d142f0e3dd1","id":"94c33121-4b7d-4cd6-9901-68207d3befd9"}}}}
    ]
    """#

    /// What the migration makes of the same data: the days are routines with the same ids.
    private var migrated: Snapshot {
        var s = fixture()
        s.routines = [Routine(id: "d1", name: "Upper", position: 1), Routine(id: "d2", name: "Lower", position: 2)]
        s.routineExercises = [RoutineExercise(id: "de1", routineId: "d1", exerciseId: "bench", position: 1, targetSets: 3, repMin: 5, repMax: 8)]
        s.schedule = []
        s.sessions = []
        s.setLogs = []
        s.settings = Settings(restSeconds: 90, scheduleMode: .rotation, rotationPerWeek: 3, rotationSince: "2026-12-01T10:00:00Z")
        return s
    }

    private func updatedPhone(_ backend: FakeBackend) throws -> Store {
        let directory = FileManager.default.temporaryDirectory.appending(path: "UpgradeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(snapshot.utf8).write(to: directory.appending(path: "snapshot.json"))
        try Data(outbox.utf8).write(to: directory.appending(path: "outbox.json"))
        return try Store(directory: directory, backend: backend)
    }

    @Test func theSavedCopyStillLoadsOffline() throws {
        let store = try updatedPhone(FakeBackend(migrated))
        #expect(store.loadError == nil)
        let v = try #require(store.view)
        #expect(v.session["planned"]?.routineId == "d1")
        #expect(v.session["freeMeso"]?.isFreestyle == true)
        #expect(v.lastSets("bench").map(\.weightKg) == [60])
        #expect(v.data.settings?.restSeconds == 75)
    }

    @Test func unsyncedChangesAreSent() async throws {
        let backend = FakeBackend(migrated)
        let store = try updatedPhone(backend)
        #expect(store.outbox.map(\.row.table) == ["sessions", "set_logs", "routine_exercises", "user_settings"])
        await store.sync()
        #expect(store.outbox.isEmpty)
        #expect(backend.data.setLogs.map(\.weightKg) == [60])
        #expect(backend.data.sessions.first?.routineId == "d2")
        #expect(backend.data.routineExercises.first?.targetSets == 5)
    }

    /// The old app only knew the rest time. Sending the rest of the row would undo the migration.
    @Test func anOldSettingsChangeDoesNotResetTheSchedule() throws {
        let store = try updatedPhone(FakeBackend(migrated))
        let op = try #require(store.outbox.last)
        let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(op.row.payload)) as? [String: Int]
        #expect(payload == ["rest_seconds": 75])
    }
}
