import Foundation
import Testing
@testable import WorkoutCore

@Suite struct DataViewTests {
    let v = DataView(utc: fixture())
    let now = day("2026-12-09")

    // MARK: Workouts

    @Test func lastSetsIsTheMostRecentWorkout() {
        #expect(v.lastSets("bench").map(\.weightKg) == [105])
        #expect(v.lastSets("bench", excluding: "free2").map(\.weightKg) == [102.5])
    }

    @Test func workoutsWithoutADateComeBeforeEverythingElse() {
        let v = DataView(utc: fixture(sessions: [Session(id: "undated", routineId: "up")], sets: [set("undated", "bench", 80, 10)]))
        #expect(v.lastSets("bench").first?.weightKg == 105)
        #expect(v.workoutsByWeek.last?.start == nil)
        #expect(v.workoutsByWeek.last?.sessions.map(\.id) == ["undated"])
    }

    @Test func listsWorkoutsByWeekNewestFirst() {
        let v = DataView(utc: fixture(sessions: [Session(id: "empty", startedAt: "2026-12-08T10:00:00Z")]))
        #expect(v.workoutsByWeek.map { $0.sessions.map(\.id) } == [["free2"], ["free1", "upper"]])
        #expect(v.workoutsByWeek.map(\.start) == [Timestamp.date("2026-12-07T00:00:00Z"), Timestamp.date("2026-11-30T00:00:00Z")])
    }

    /// Changing the date of a workout moves it to another week: nothing about the week is stored.
    @Test func theWeekFollowsFromTheDate() {
        var s = fixture()
        s.sessions[0].startedAt = "2026-12-08T10:00:00Z"
        let v = DataView(utc: s)
        #expect(v.days(inWeekOf: now)[1].doneBy?.id == "upper")
        #expect(v.trained(inWeekOf: day("2026-12-01")).map(\.id) == ["free1"])
    }

    @Test func entriesAreOrderedDeduplicatedAndIncludeSetOnlyExercises() {
        let v = DataView(utc: fixture(rows: [
            SessionExercise(id: "r1", sessionId: "free1", exerciseId: "press", position: 2),
            SessionExercise(id: "r2", sessionId: "free1", exerciseId: "curl", position: 1, targetSets: 4),
            SessionExercise(id: "r3", sessionId: "free1", exerciseId: "curl", position: 3), // added on another device
        ]))
        #expect(v.entries(of: "free1").map(\.exerciseId) == ["curl", "press", "bench"])
        #expect(v.entries(of: "free1").map(\.targetSets) == [4, nil, nil])
    }

    /// Workouts from before routines have no rows of their own.
    @Test func olderWorkoutsFollowTheOrderOfTheirRoutine() {
        var s = fixture(sets: [set("upper", "curl", 20, 10, at: "2026-12-01T10:01:00Z"), set("upper", "press", 60, 10, at: "2026-12-01T10:30:00Z")])
        s.routineExercises.append(RoutineExercise(routineId: "up", exerciseId: "press", position: 2))
        #expect(DataView(utc: s).entries(of: "upper").map(\.exerciseId) == ["bench", "press", "curl"])
    }

    @Test func onlyARecentRoutineWorkoutIsResumed() {
        let v = DataView(utc: fixture(
            sessions: [
                Session(id: "forgotten", routineId: "low", startedAt: "2026-11-09T10:00:00Z"),
                Session(id: "late", routineId: "up", startedAt: "2026-12-08T22:30:00Z"),
            ],
            sets: [set("forgotten", "squat", 100, 5, at: "2026-11-09T10:10:00Z"), set("late", "bench", 100, 5, at: "2026-12-08T23:30:00Z")]))
        #expect(v.openWorkout(ofRoutine: "low", at: now) == nil)
        #expect(v.openWorkout(ofRoutine: "up", at: Timestamp.date("2026-12-09T00:30:00Z")!)?.id == "late") // past midnight
        #expect(v.openWorkout(ofRoutine: "up", at: Timestamp.date("2026-12-09T18:00:00Z")!) == nil)
        #expect(v.openWorkout(at: Timestamp.date("2026-12-08T23:45:00Z")!)?.id == "late")
        #expect(self.v.openWorkout(at: now) == nil)
    }

    @Test func aBackdatedWorkoutCanStillBeResumed() {
        let v = DataView(utc: fixture(
            sessions: [Session(id: "back", routineId: "low", startedAt: "2026-12-02T10:00:00Z")],
            sets: [set("back", "squat", 100, 5, at: "2026-12-09T11:00:00Z")]))
        #expect(v.openWorkout(ofRoutine: "low", at: now)?.id == "back")
    }

    @Test func anOpenFreestyleWorkoutIsResumedWhateverItsAge() {
        let v = DataView(utc: fixture(sessions: [Session(id: "old", startedAt: "2026-12-06T10:00:00Z"), Session(id: "new", startedAt: "2026-12-07T10:00:00Z")]))
        #expect(v.openWorkout(at: day("2026-12-20"))?.id == "new")
    }

    // MARK: Volume

    @Test func volumeComparesTheWeekWithTheSchedule() {
        #expect(v.volume(weekOf: day("2026-12-01")) == [
            MuscleVolume(muscle: "Biceps", logged: 1, planned: 0),
            MuscleVolume(muscle: "Chest", logged: 2, planned: 3),
            MuscleVolume(muscle: "Quads", logged: 0, planned: 4),
        ])
    }

    @Test func aRotationPlansItsAverageWorkout() {
        var s = fixture()
        s.schedule = [("up", 1), (nil, 2), ("low", 3), ("up", 4)].map { ScheduleEntry(id: "\($1)", kind: .rotation, position: $1, routineId: $0) }
        s.settings = Settings(scheduleMode: .rotation, rotationPerWeek: 4)
        // A round is 6 chest and 4 quad sets in 3 workouts; at 4 a week that is 8 and 5⅓.
        let planned = Dictionary(uniqueKeysWithValues: DataView(utc: s).volume(weekOf: now).map { ($0.muscle, $0.planned) })
        #expect(planned["Chest"] == 8)
        #expect(abs((planned["Quads"] ?? 0) - 16.0 / 3) < 0.001)
    }

    @Test func musclesAreSplitByWhatIsLeft() {
        // 1 Dec: 2 of 3 chest sets, no quads, and 1 biceps set that wasn't planned.
        let week = v.muscleWeek(of: day("2026-12-01"))
        #expect(week.toTrain.map(\.muscle) == ["Quads", "Chest"])
        #expect(week.toTrain.map(\.left) == [4, 1])
        #expect(week.done.map(\.muscle) == ["Biceps"])
        #expect(week.logged == 2 && week.planned == 7) // the biceps set isn't part of the plan
    }

    @Test func extraSetsForOneMuscleDontCountForAnother() {
        let v = DataView(utc: fixture(sets: (2...9).map { set("upper", "bench", 100, 5, n: $0) }))
        let week = v.muscleWeek(of: day("2026-12-01"))
        #expect(week.done.first { $0.muscle == "Chest" }?.logged == 10)
        #expect(week.logged == 3 && week.planned == 7)
    }

    @Test func aCrumbOfASetIsDone() {
        #expect(MuscleVolume(muscle: "Quads", logged: 5.3, planned: 16.0 / 3).left == 0)
        #expect(MuscleVolume(muscle: "Quads", logged: 5, planned: 5.5).left == 0.5)
        #expect(MuscleVolume(muscle: "Quads", logged: 6, planned: 5).left == 0)
    }

    // MARK: Progress

    @Test func liftsAreSortedByGain() {
        // Against 1 Dec: squat loses 5 kg, curl gains 2 reps, press gains 2.5 kg like bench does.
        let v = DataView(utc: fixture(sets: [
            set("upper", "squat", 100, 5), set("free2", "squat", 95, 5), set("free2", "curl", 20, 12), set("upper", "press", 50, 8), set("free2", "press", 52.5, 5),
        ]))
        let lifts = v.lifts(over: .recent, at: now)
        #expect(lifts.map(\.id) == ["bench", "press", "curl", "squat"]) // bench is in the schedule, so it goes before press
        #expect(lifts.map(\.tops.change) == [.weight(2.5), .weight(2.5), .reps(2), .weight(-5)])
    }

    @Test func oneWeekIsNotAChange() {
        #expect(v.tops("curl", over: .allTime, at: now).count == 1)
        #expect(v.tops("curl", over: .allTime, at: now).change == nil)
        #expect(v.lifts(over: .recent, at: now).map(\.id) == ["bench", "squat", "curl"]) // without a gain, the order of the schedule
    }

    @Test func progressTakesTheBestSetOfEachWeek() {
        let tops = v.tops("bench", over: .allTime, at: now)
        #expect(tops.map(\.week) == [Timestamp.date("2026-11-30T00:00:00Z"), Timestamp.date("2026-12-07T00:00:00Z")])
        #expect(tops.map(\.top.weightKg) == [102.5, 105]) // 100 on Tuesday and 102.5 on Thursday share a week
        #expect(tops[0].date == Timestamp.date("2026-12-03T10:00:00Z"))
        #expect(tops.allTimeBest?.top.weightKg == 105)
        #expect(tops.weightChange == 2.5)
    }

    @Test func recentProgressIsTheLastTwelveWeeks() {
        // The 12 weeks up to 9 Dec start on Monday 21 Sep.
        let v = DataView(utc: fixture(
            sessions: [Session(id: "in", startedAt: "2026-09-21T10:00:00Z"), Session(id: "out", startedAt: "2026-09-20T10:00:00Z")],
            sets: [set("in", "bench", 90, 5), set("out", "bench", 80, 5), set("out", "press", 80, 5)]))
        #expect(v.tops("bench", over: .recent, at: now).map(\.top.weightKg) == [90, 102.5, 105])
        #expect(v.tops("bench", over: .allTime, at: now).count == 4)
        #expect(v.statsExercises(over: .recent, at: now).map(\.id) == ["bench", "squat", "curl"])
        #expect(v.statsExercises(over: .allTime, at: now).map(\.id) == ["bench", "squat", "curl", "press"])
        #expect(v.topMover(v.data.exercises, over: .recent, at: now)?.exercise.id == "bench")
    }
}
