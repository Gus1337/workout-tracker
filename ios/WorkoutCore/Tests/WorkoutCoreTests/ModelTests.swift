import Foundation
import Testing
@testable import WorkoutCore

@Suite struct ModelTests {
    private func json(_ value: some Encodable) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as! [String: Any]
    }

    /// A missing key would leave the old value in Supabase.
    @Test func clearedColumnsAreSentAsNull() throws {
        let session = try json(Session(id: "s"))
        for key in ["routine_id", "gym_id", "started_at", "finished_at"] { #expect(session[key] is NSNull, "\(key)") }
        let exercise = try json(Exercise(id: "e"))
        for key in ["gym_id", "secondary_muscle", "rest_seconds", "catalogue_id"] { #expect(exercise[key] is NSNull, "\(key)") }
        #expect(try json(ScheduleEntry(kind: .rotation, position: 1, routineId: nil))["routine_id"] is NSNull)
        #expect(try json(Settings())["rotation_since"] is NSNull)
        let row = try json(SessionExercise(sessionId: "s", exerciseId: "e", position: 1))
        for key in ["target_sets", "rep_min", "rep_max"] { #expect(row[key] is NSNull, "\(key)") }
        #expect(try json(set("s", "e", 1, 1))["logged_at"] is NSNull)
    }

    @Test func rowsHaveExactlyTheDatabaseColumns() throws {
        #expect(try json(Exercise()).keys.sorted() == ["archived", "catalogue_id", "gym_id", "id", "name", "primary_muscle", "rest_seconds", "secondary_muscle", "variant", "weight_step"])
        #expect(try json(set("s", "e", 1, 1)).keys.sorted() == ["exercise_id", "id", "logged_at", "reps", "session_id", "set_number", "weight_kg"])
        #expect(try json(Session()).keys.sorted() == ["finished_at", "gym_id", "id", "routine_id", "started_at"])
        #expect(try json(Routine(name: "A", position: 1)).keys.sorted() == ["archived", "id", "name", "position"])
        #expect(try json(RoutineExercise(routineId: "r", exerciseId: "e", position: 1)).keys.sorted()
            == ["exercise_id", "id", "position", "rep_max", "rep_min", "routine_id", "target_sets"])
        #expect(try json(ScheduleEntry(kind: .week, position: 1, routineId: "r")).keys.sorted() == ["id", "kind", "position", "routine_id"])
        #expect(try json(Settings()).keys.sorted() == ["rest_seconds", "rotation_per_week", "rotation_since", "schedule_mode"])
    }

    @Test func readsASupabaseRow() throws {
        let row = #"{"id":"a","user_id":"u","name":"Row","variant":"","gym_id":null,"archived":false,"primary_muscle":"Back","secondary_muscle":"Biceps","weight_step":1.25,"rest_seconds":null,"created_at":"2026-12-14T10:00:00+00:00"}"#
        let e = try JSONDecoder().decode(Exercise.self, from: Data(row.utf8))
        // Also what a phone saved before catalogue_id existed: it must still load.
        #expect(e == Exercise(id: "a", name: "Row", primaryMuscle: "Back", secondaryMuscle: "Biceps", weightStep: 1.25))
        let linked = row.replacingOccurrences(of: #""rest_seconds":null"#, with: #""rest_seconds":null,"catalogue_id":"0025""#)
        #expect(try JSONDecoder().decode(Exercise.self, from: Data(linked.utf8)).catalogueId == "0025")
    }

    /// Rows already saved in Supabase use these ids, so the values must never change.
    @Test func sharedIdsMatchTheWebApp() {
        let (session, exercise) = ("74ea3b31-efc4-5e46-aabf-5608771e8e4b", "22222222-2222-4222-8222-222222222222")
        #expect(RowID.set(sessionId: session, exerciseId: exercise, setNumber: 2) == "374ddcb7-5ef0-5214-ad0c-f7d83d1436e9")
    }

    @Test func formatsWeightsAndSets() {
        #expect([45, 31.25, 41.5].map(Format.kg) == ["45", "31.25", "41.5"])
        #expect(Format.summary([set("s", "e", 77.5, 8), set("s", "e", 77.5, 7, n: 2)]) == "77.5 kg × 8 · 7")
        #expect(Format.summary([set("s", "e", 45, 6), set("s", "e", 40, 7, n: 2)]) == "45 × 6 · 40 × 7")
    }

    @Test func readsBothTimestampStyles() throws {
        let web = try #require(Timestamp.date("2026-12-14T10:00:00.500Z"))
        let postgres = try #require(Timestamp.date("2026-12-14T10:00:00.500000+00:00"))
        #expect(web == postgres)
        #expect(Timestamp.date("2026-12-14T10:00:00Z") == web.addingTimeInterval(-0.5))
        #expect(Timestamp.string(web) == "2026-12-14T10:00:00.500Z")
    }

    @Test func movingADateKeepsTheTimeOfDay() throws {
        let from = try #require(Timestamp.date("2026-12-14T18:30:15Z")), to = try #require(Timestamp.date("2026-11-02T00:00:00Z"))
        #expect(Timestamp.string(Timestamp.moved(from, toDayOf: to, calendar: utc)) == "2026-11-02T18:30:15.000Z")
    }

    @Test func classifiesFailures() {
        for status in [nil, 0, 401, 408, 429, 500, 503] { #expect(BackendError(status: status, message: "x") == .unavailable) }
        for status in [400, 403, 409] { #expect(BackendError(status: status, message: "x") == .rejected("x")) }
    }
}
