import Testing
@testable import WorkoutCore

struct ScreenRulesTests {
    private func set(_ n: Int, _ kg: Double, _ reps: Int, exercise: String = "e", at: String? = nil) -> SetLog {
        SetLog(id: "\(exercise)\(n)", sessionId: "s", exerciseId: exercise, setNumber: n, weightKg: kg, reps: reps, loggedAt: at)
    }

    @Test func rowsPrefillFromLastTime() {
        let rows = SetRow.rows(count: 3, logged: [], last: [set(1, 60, 8), set(2, 55, 9)])
        #expect(rows.map(\.value) == [SetValue(weightKg: 60, reps: 8), SetValue(weightKg: 55, reps: 9), SetValue(weightKg: 55, reps: 9)])
        #expect(rows.allSatisfy { !$0.isDone && !$0.beatsLast })
    }

    @Test func newExercisesCopyTheRowAbove() {
        let rows = SetRow.rows(count: 3, drafts: [1: SetValue(weightKg: 20, reps: 12)], logged: [], last: [])
        #expect(rows.map(\.value.weightKg) == [20, 20, 20])
        #expect(SetRow.rows(count: 1, logged: [], last: []).first?.value == SetValue())
    }

    @Test func anEditedSetIsNoLongerDone() {
        let logged = [set(1, 60, 9)]
        let last = [set(1, 60, 8)]
        let saved = SetRow.rows(count: 1, logged: logged, last: last)[0]
        #expect(saved.isDone && saved.beatsLast)
        #expect(!SetRow.rows(count: 1, drafts: [1: SetValue(weightKg: 62.5, reps: 9)], logged: logged, last: last)[0].isDone)
    }

    @Test func extraLoggedSetsAlwaysShow() {
        #expect(SetRow.rows(count: 2, logged: [set(4, 60, 8)], last: []).count == 4)
    }

    private var library: DataView {
        var s = Snapshot()
        s.gyms = [Gym(id: "home", name: "Home"), Gym(id: "city", name: "City")]
        s.exercises = [
            Exercise(id: "other", name: "Press", variant: "City", gymId: "city"),
            Exercise(id: "old", name: "Curl", primaryMuscle: "Biceps"),
            Exercise(id: "recent", name: "Row", primaryMuscle: "Back", secondaryMuscle: "Biceps"),
            Exercise(id: "here", name: "Fly", gymId: "home"),
            Exercise(id: "gone", name: "Gone", archived: true),
        ]
        s.setLogs = [set(1, 1, 1, exercise: "old", at: "2026-01-01"), set(1, 1, 1, exercise: "recent", at: "2026-02-01")]
        return DataView(s)
    }

    @Test func pickerPutsThisGymFirstThenRecent() {
        #expect(library.pickable(at: "home", excluding: []).map(\.id) == ["here", "recent", "old", "other"])
        #expect(library.pickable(at: nil, excluding: ["recent"]).map(\.id) == ["old", "here", "other"])
        #expect(library.pickable(at: nil, excluding: [], matching: " city ").map(\.id) == ["other"])
    }

    @Test func libraryGroupsByMuscleAndHidesArchived() {
        #expect(library.library().map(\.muscle) == ["Back", "Biceps", "Chest"])
        #expect(library.search("biceps").map(\.id) == ["old", "recent"]) // main muscle before secondary
        #expect(library.search("gone").isEmpty && library.search("gone", includeArchived: true).map(\.id) == ["gone"])
        #expect(library.library(muscle: "Chest", includeArchived: true).flatMap(\.exercises).map(\.id) == ["here", "gone", "other"])
    }
}
