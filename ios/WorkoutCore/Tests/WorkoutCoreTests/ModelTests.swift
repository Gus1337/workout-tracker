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
        for key in ["mesocycle_id", "workout_day_id", "week", "gym_id", "started_at", "finished_at"] { #expect(session[key] is NSNull, "\(key)") }
        let exercise = try json(Exercise(id: "e"))
        for key in ["gym_id", "secondary_muscle", "rest_seconds", "catalogue_id"] { #expect(exercise[key] is NSNull, "\(key)") }
        #expect(try json(Mesocycle(number: 1, weeks: 4, status: .done))["started_at"] is NSNull)
        #expect(try json(set("s", "e", 1, 1))["logged_at"] is NSNull)
    }

    @Test func rowsHaveExactlyTheDatabaseColumns() throws {
        #expect(try json(Exercise()).keys.sorted() == ["archived", "catalogue_id", "gym_id", "id", "name", "primary_muscle", "rest_seconds", "secondary_muscle", "variant", "weight_step"])
        #expect(try json(set("s", "e", 1, 1)).keys.sorted() == ["exercise_id", "id", "logged_at", "reps", "session_id", "set_number", "weight_kg"])
        #expect(try json(DayExercise(workoutDayId: "d", exerciseId: "e", position: 1)).keys.sorted()
            == ["exercise_id", "id", "position", "rep_max", "rep_min", "target_sets", "workout_day_id"])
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
        let (day, exercise) = ("11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222")
        let session = RowID.plannedSession(dayId: day, week: 3)
        #expect(session == "74ea3b31-efc4-5e46-aabf-5608771e8e4b")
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
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let from = try #require(Timestamp.date("2026-12-14T18:30:15Z")), to = try #require(Timestamp.date("2026-11-02T00:00:00Z"))
        #expect(Timestamp.string(Timestamp.moved(from, toDayOf: to, calendar: utc)) == "2026-11-02T18:30:15.000Z")
        #expect(Timestamp.day(from, calendar: utc) == "2026-12-14")
    }

    @Test func classifiesFailures() {
        for status in [nil, 0, 401, 408, 429, 500, 503] { #expect(BackendError(status: status, message: "x") == .unavailable) }
        for status in [400, 403, 409] { #expect(BackendError(status: status, message: "x") == .rejected("x")) }
    }
}
