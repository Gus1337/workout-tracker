import Foundation
@testable import WorkoutCore

// Two routines, Upper (bench) and Lower (squat), on Tuesday and Thursday. Curl is only ever trained
// freestyle. Workouts: Upper on Tue 1 Dec 2026, freestyle on Thu 3 Dec, freestyle on Mon 7 Dec.

func ex(_ id: String, _ primary: String, variant: String = "") -> Exercise {
    Exercise(id: id, name: id, variant: variant, primaryMuscle: primary)
}

func set(_ session: String, _ exercise: String, _ kg: Double, _ reps: Int, n: Int = 1, at: String? = nil) -> SetLog {
    SetLog(id: "\(session)-\(exercise)-\(n)", sessionId: session, exerciseId: exercise, setNumber: n, weightKg: kg, reps: reps, loggedAt: at)
}

func fixture(sessions: [Session] = [], sets: [SetLog] = [], rows: [SessionExercise] = []) -> Snapshot {
    var s = Snapshot()
    s.exercises = [ex("bench", "Chest"), ex("curl", "Biceps"), ex("press", "Chest", variant: "Hammer Strength"), ex("squat", "Quads")]
    s.routines = [Routine(id: "up", name: "Upper", position: 1), Routine(id: "low", name: "Lower", position: 2)]
    s.routineExercises = [
        RoutineExercise(id: "re1", routineId: "up", exerciseId: "bench", position: 1, targetSets: 3, repMin: 5, repMax: 8),
        RoutineExercise(id: "re2", routineId: "low", exerciseId: "squat", position: 1, targetSets: 4, repMin: 5, repMax: 8),
    ]
    s.schedule = [
        ScheduleEntry(id: "tue", kind: .week, position: 2, routineId: "up"),
        ScheduleEntry(id: "thu", kind: .week, position: 4, routineId: "low"),
    ]
    s.settings = Settings()
    s.sessions = [
        Session(id: "upper", routineId: "up", startedAt: "2026-12-01T10:00:00Z", finishedAt: "2026-12-01T11:00:00Z"),
        Session(id: "free1", startedAt: "2026-12-03T10:00:00Z", finishedAt: "2026-12-03T11:00:00Z"),
        Session(id: "free2", startedAt: "2026-12-07T10:00:00Z", finishedAt: "2026-12-07T11:00:00Z"),
    ] + sessions
    s.setLogs = [set("upper", "bench", 100, 5), set("free1", "bench", 102.5, 5), set("free1", "curl", 20, 10), set("free2", "bench", 105, 3)] + sets
    s.sessionExercises = rows
    return s
}

let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = .gmt
    c.firstWeekday = 2
    return c
}()

/// Noon UTC on a day like "2026-12-01".
func day(_ text: String) -> Date { Timestamp.date("\(text)T12:00:00Z")! }

extension DataView {
    /// Always in UTC, so tests don't depend on where they run.
    init(utc data: Snapshot) { self.init(data, calendar: WorkoutCoreTests.utc) }
}
