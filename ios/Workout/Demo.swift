#if DEBUG
import Foundation
import WorkoutCore

/// Made-up data and a server that accepts everything. Used by previews and the -demo launch argument.
actor DemoBackend: Backend {
    private var data = DemoBackend.sample()

    func send(_ op: Op) async throws(BackendError) { data.apply(op) }

    func pull() async throws(BackendError) -> Snapshot { data }

    private static func sample() -> Snapshot {
        var s = Snapshot()
        let names = [("Bench press", "Chest"), ("Chest-supported row", "Back"), ("Lateral raise", "Shoulders"), ("Squat", "Quads"), ("Leg curl", "Hamstrings")]
        s.exercises = names.map { Exercise(id: $0.0, name: $0.0, variant: $0.0 == "Lateral raise" ? "Cable" : "", primaryMuscle: $0.1) }
        s.mesocycles = [Mesocycle(id: "m", number: 12, weeks: 5, status: .active)]
        s.workoutDays = ["Upper", "Lower", "Upper", "Lower"].enumerated().map { WorkoutDay(id: "d\($0)", mesocycleId: "m", position: $0 + 1, name: $1) }
        for day in s.workoutDays {
            let exercises = day.name == "Upper" ? s.exercises.prefix(3) : s.exercises.suffix(2)
            s.dayExercises += exercises.enumerated().map { DayExercise(workoutDayId: day.id, exerciseId: $1.id, position: $0 + 1) }
        }
        for slot in 0..<6 { // week 1, then half of week 2
            let day = s.workoutDays[slot % 4], id = "s\(slot)"
            s.sessions.append(Session(id: id, mesocycleId: "m", workoutDayId: day.id, week: slot / 4 + 1, startedAt: "2026-12-0\(slot + 1)T17:00:00Z", finishedAt: "2026-12-0\(slot + 1)T18:00:00Z"))
            for item in s.dayExercises where item.workoutDayId == day.id && item.exerciseId != "Lateral raise" {
                s.setLogs += (1...3).map { SetLog(id: "\(id)-\(item.exerciseId)-\($0)", sessionId: id, exerciseId: item.exerciseId, setNumber: $0, weightKg: 60 + 2.5 * Double(slot), reps: 11 - $0) }
            }
        }
        s.gyms = [Gym(id: "g1", name: "City Gym"), Gym(id: "g2", name: "Home")]
        // An older mesocycle and a finished freestyle workout, so lifetime progress has something to show.
        s.mesocycles.append(Mesocycle(id: "m0", number: 11, weeks: 3, status: .done))
        s.workoutDays.append(WorkoutDay(id: "old", mesocycleId: "m0", position: 1, name: "Upper"))
        for week in 1...3 {
            s.sessions.append(Session(id: "o\(week)", mesocycleId: "m0", workoutDayId: "old", week: week, startedAt: "2026-11-0\(week)T17:00:00Z", finishedAt: "2026-11-0\(week)T18:00:00Z"))
            s.setLogs.append(SetLog(id: "o\(week)", sessionId: "o\(week)", exerciseId: "Bench press", setNumber: 1, weightKg: 50 + 2.5 * Double(week), reps: 8))
        }
        s.sessions.append(Session(id: "f", startedAt: "2026-11-20T17:00:00Z", finishedAt: "2026-11-20T18:00:00Z"))
        s.setLogs.append(SetLog(id: "f", sessionId: "f", exerciseId: "Bench press", setNumber: 1, weightKg: 57.5, reps: 9))
        return s
    }
}
#endif
