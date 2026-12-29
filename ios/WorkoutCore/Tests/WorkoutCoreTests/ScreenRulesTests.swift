import Testing
@testable import WorkoutCore

struct ScreenRulesTests {
    private func set(_ n: Int, _ kg: Double, _ reps: Int, exercise: String = "e", at: String? = nil) -> SetLog {
        SetLog(id: "\(exercise)\(n)", sessionId: "s", exerciseId: exercise, setNumber: n, weightKg: kg, reps: reps, loggedAt: at)
    }

    @Test func rowsPrefillFromLastTime() {
        let rows = SetRow.rows(count: 3, logged: [], last: [set(1, 60, 8), set(2, 55, 9)])
        #expect(rows.map(\.value) == [SetValue(weightKg: 60, reps: 8), SetValue(weightKg: 55, reps: 9), SetValue(weightKg: 55, reps: 9)])
        #expect(rows.allSatisfy { !$0.isDone && $0.gain == nil })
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
        #expect(saved.isDone && saved.gain == .reps(1))
        #expect(!SetRow.rows(count: 1, drafts: [1: SetValue(weightKg: 62.5, reps: 9)], logged: logged, last: last)[0].isDone)
    }

    @Test func extraLoggedSetsAlwaysShow() {
        #expect(SetRow.rows(count: 2, logged: [set(4, 60, 8)], last: []).count == 4)
    }

    @Test func aGainIsInKilosOrElseInReps() {
        #expect(set(1, 77.5, 6).change(from: set(1, 75, 8)) == .weight(2.5)) // heavier counts, also for fewer reps
        #expect(set(1, 75, 9).change(from: set(1, 75, 8)) == .reps(1))
        #expect(set(1, 72.5, 12).change(from: set(1, 75, 8)) == .weight(-2.5))
        #expect(set(1, 75, 8).change(from: set(1, 75, 8)) == nil && set(1, 75, 8).change(from: nil) == nil)
        #expect(SetChange.reps(1).isGain && !SetChange.weight(-2.5).isGain && !SetChange.reps(-1).isGain)
    }

    @Test func onlyGainsShowOnASet() {
        let last = [set(1, 60, 8), set(2, 60, 6)]
        let rows = SetRow.rows(count: 4, logged: [set(1, 57.5, 8), set(2, 60, 6), set(3, 60, 7)], last: last)
        #expect(rows.map(\.gain) == [nil, nil, .reps(1), nil]) // a third set is measured against the last one
        #expect(rows.map(\.last?.setNumber) == [1, 2, nil, nil])
    }

    @Test func theCurrentSetIsTheFirstNotDone() {
        let logged = [set(1, 60, 8), set(2, 60, 8)]
        let rows = SetRow.rows(count: 3, logged: logged, last: [])
        #expect(rows.current()?.number == 3)
        #expect(rows.current(picked: 1)?.number == 1) // reopened
        #expect(rows.current(picked: 9)?.number == 3) // a set that is gone
        #expect(SetRow.rows(count: 2, logged: logged, last: []).current() == nil)
        let edited = SetRow.rows(count: 3, drafts: [2: SetValue(weightKg: 62.5, reps: 8)], logged: logged, last: [])
        #expect(edited.current()?.number == 2) // an unsaved edit has to be saved again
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

    @Test func onlyMusclesYouHaveExercisesForAreOffered() {
        #expect(library.libraryMuscles() == ["Back", "Biceps", "Chest"])
        #expect(library.libraryMuscles(keeping: "Quads") == ["Back", "Biceps", "Chest", "Quads"]) // chosen in the catalogue
        var s = library.data
        s.exercises = [Exercise(id: "gone", name: "Gone", archived: true, primaryMuscle: "Calves")]
        #expect(DataView(s).libraryMuscles().isEmpty && DataView(s).libraryMuscles(includeArchived: true) == ["Calves"])
    }

    @Test func libraryGroupsByMuscleAndHidesArchived() {
        #expect(library.library().map(\.muscle) == ["Back", "Biceps", "Chest"])
        #expect(library.search("biceps").map(\.id) == ["old", "recent"]) // main muscle before secondary
        #expect(library.search("gone").isEmpty && library.search("gone", includeArchived: true).map(\.id) == ["gone"])
        #expect(library.library(muscle: "Chest", includeArchived: true).flatMap(\.exercises).map(\.id) == ["here", "gone", "other"])
    }
}
