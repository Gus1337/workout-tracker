import Foundation
@testable import WorkoutCore

// The same fixture as src/lib/selectors.test.ts.
// Mesocycle 1 (active, 4 weeks) with two days. Bench is planned on day 1; curl is only ever
// trained freestyle. Sessions: planned day 1 week 1, a freestyle counted in week 1, and a
// freestyle outside any mesocycle, in that order in time.

func ex(_ id: String, _ primary: String, variant: String = "") -> Exercise {
    Exercise(id: id, name: id, variant: variant, primaryMuscle: primary)
}

func set(_ session: String, _ exercise: String, _ kg: Double, _ reps: Int, n: Int = 1) -> SetLog {
    SetLog(id: "\(session)-\(exercise)-\(n)", sessionId: session, exerciseId: exercise, setNumber: n, weightKg: kg, reps: reps)
}

func fixture(sessions: [Session] = [], sets: [SetLog] = [], rows: [SessionExercise] = []) -> Snapshot {
    var s = Snapshot()
    s.exercises = [ex("bench", "Chest"), ex("curl", "Biceps"), ex("press", "Chest", variant: "Hammer Strength")]
    s.mesocycles = [Mesocycle(id: "m1", number: 1, weeks: 4, status: .active)]
    s.workoutDays = [
        WorkoutDay(id: "d1", mesocycleId: "m1", position: 1, name: "Upper"),
        WorkoutDay(id: "d2", mesocycleId: "m1", position: 2, name: "Lower"),
    ]
    s.dayExercises = [DayExercise(id: "de1", workoutDayId: "d1", exerciseId: "bench", position: 1, targetSets: 3, repMin: 5, repMax: 8)]
    s.sessions = [
        Session(id: "planned", mesocycleId: "m1", workoutDayId: "d1", week: 1, startedAt: "2026-12-01T10:00:00Z", finishedAt: "2026-12-01T11:00:00Z"),
        Session(id: "freeMeso", mesocycleId: "m1", week: 1, startedAt: "2026-12-03T10:00:00Z", finishedAt: "2026-12-03T11:00:00Z"),
        Session(id: "freeSolo", startedAt: "2026-12-05T10:00:00Z", finishedAt: "2026-12-05T11:00:00Z"),
    ] + sessions
    s.setLogs = [set("planned", "bench", 100, 5), set("freeMeso", "bench", 102.5, 5), set("freeMeso", "curl", 20, 10), set("freeSolo", "bench", 105, 3)] + sets
    s.sessionExercises = rows
    return s
}
