import Foundation
import Testing
@testable import WorkoutCore

/// Routines A to D, scheduled one way or the other, with workouts written as "A 2026-12-01".
private func view(week: [Int: String] = [:], loop: [String] = [], perWeek: Int = 4, since: String? = nil, _ workouts: [String] = [], archived: Set<String> = []) -> DataView {
    var s = Snapshot()
    s.routines = ["A", "B", "C", "D"].enumerated().map { Routine(id: $1, name: $1, position: $0 + 1, archived: archived.contains($1)) }
    s.schedule = week.map { ScheduleEntry(id: "w\($0)", kind: .week, position: $0, routineId: $1) }
        + loop.enumerated().map { ScheduleEntry(id: "r\($0)", kind: .rotation, position: $0 + 1, routineId: $1 == "rest" ? nil : $1) }
    s.settings = Settings(scheduleMode: loop.isEmpty ? .week : .rotation, rotationPerWeek: perWeek, rotationSince: since.map { "\($0)T00:00:00Z" })
    for (i, text) in workouts.enumerated() {
        let parts = text.split(separator: " ")
        s.sessions.append(Session(id: "s\(i)", routineId: parts[0] == "free" ? nil : String(parts[0]), startedAt: "\(parts[1])T18:00:00Z"))
        s.setLogs.append(set("s\(i)", "e", 50, 8))
    }
    return DataView(utc: s)
}

private func name(_ next: UpNext) -> String {
    func then(_ w: UpNext.Workout?) -> String { w.map { $0.routine.name + ($0.date.map { " " + $0.formatted(.iso8601.year().month().day()) } ?? "") } ?? "-" }
    return switch next {
    case .nothing: "nothing"
    case .train(let r): "train \(r.name)"
    case .rest(let w): "rest, then \(then(w))"
    case .trained(let w): "trained, then \(then(w))"
    }
}

// Mondays: 30 Nov, 7 Dec, 14 Dec 2026.

@Suite struct RotationNumberTests {
    @Test func onlyWorkoutsAreNumbered() {
        let v = view(loop: ["A", "B", "rest", "A", "C"], archived: ["B"])
        #expect(v.rotation.places.map(\.number) == [1, nil, 2, 3]) // an archived routine leaves no gap
        #expect(v.rotationNumbers(of: "A") == [1, 2])
        #expect(v.rotationNumbers(of: "C") == [3])
        #expect(v.rotationNumbers(of: "D").isEmpty)
    }

    @Test func theNextRoutineIsKnownOnAnyDay() {
        let week = [1: "A", 2: "B"]
        #expect(view(week: week).upNext(at: day("2026-12-07")).routine?.id == "A")
        #expect(view(week: week, ["A 2026-12-07"]).upNext(at: day("2026-12-07")).routine?.id == "B") // done for today
        #expect(view(week: week).upNext(at: day("2026-12-09")).routine?.id == "A") // rest day
        #expect(view(loop: ["A", "B"], ["A 2026-12-07"]).upNext(at: day("2026-12-08")).routine?.id == "B")
        #expect(view().upNext(at: day("2026-12-07")).routine == nil)
    }
}

@Suite struct FixedWeekTests {
    private let week = [1: "A", 2: "B", 4: "A", 5: "C"]

    @Test func suggestsTodaysRoutineOrTheNextOne() {
        #expect(name(view(week: week).upNext(at: day("2026-12-07"))) == "train A")
        #expect(name(view(week: week).upNext(at: day("2026-12-09"))) == "rest, then A 2026-12-10")
        #expect(name(view(week: week, ["A 2026-12-07"]).upNext(at: day("2026-12-07"))) == "trained, then B 2026-12-08")
        #expect(name(view(week: week).upNext(at: day("2026-12-13"))) == "rest, then A 2026-12-14") // Sunday: next week's Monday
        #expect(name(view().upNext(at: day("2026-12-07"))) == "nothing")
    }

    @Test func aMissedDayCanBeDoneLaterThatWeek() {
        let before = view(week: week, ["A 2026-12-07"]).days(inWeekOf: day("2026-12-09"))
        #expect(before.map(\.isMissed) == [false, true, false, false, false, false, false])
        let after = view(week: week, ["A 2026-12-07", "B 2026-12-09"]).days(inWeekOf: day("2026-12-09"))
        #expect(after.contains(where: \.isMissed) == false)
        #expect(after[1].doneBy?.id == "s1" && !after[1].trained && after[2].trained)
    }

    @Test func aRoutineOnTwoDaysTicksOffItsOwnDayFirst() {
        let missedMonday = view(week: week, ["A 2026-12-10"]).days(inWeekOf: day("2026-12-11"))
        #expect(missedMonday[0].isMissed && missedMonday[3].doneBy != nil)
        // Done early on Wednesday, with Monday already done: that is Thursday's.
        let early = view(week: week, ["A 2026-12-07", "A 2026-12-09"])
        #expect(early.days(inWeekOf: day("2026-12-10"))[3].doneBy?.id == "s1")
        #expect(name(early.upNext(at: day("2026-12-10"))) == "rest, then C 2026-12-11")
    }

    @Test func otherWorkoutsAreExtra() {
        let v = view(week: week, ["A 2026-12-07", "D 2026-12-08", "free 2026-12-09", "A 2026-12-06"])
        #expect(v.progress(inWeekOf: day("2026-12-09")) == WeekProgress(done: 1, planned: 4, extra: 2))
        #expect(v.days(inWeekOf: day("2026-12-09"))[1].isMissed)
    }

    @Test func sundayBelongsToTheWeekBefore() {
        let v = view(week: week, ["C 2026-12-13"])
        #expect(v.days(inWeekOf: day("2026-12-13"))[4].doneBy != nil)
        #expect(v.days(inWeekOf: day("2026-12-14")).allSatisfy { $0.doneBy == nil })
        #expect(v.weekday(day("2026-12-13")) == 7 && v.weekday(day("2026-12-14")) == 1)
        #expect(v.weekStart(day("2027-01-02")) == v.weekStart(day("2026-12-28"))) // across the new year
    }

    /// Two devices can fill the same day while offline.
    @Test func twoEntriesForOneDayCountOnce() {
        var s = view(week: week).data
        s.schedule.append(ScheduleEntry(id: "zz", kind: .week, position: 1, routineId: "D"))
        let v = DataView(utc: s)
        #expect(v.weekPlan[1]?.id == "A")
        #expect(v.scheduledRoutines.map(\.id) == ["A", "B", "A", "C"])
    }

    @Test func archivedRoutinesDropOut() {
        #expect(view(week: week, archived: ["A"]).weekPlan.keys.sorted() == [2, 5])
    }
}

@Suite struct RotationTests {
    private func next(_ loop: [String], _ workouts: [String], since: String? = nil, on date: String = "2026-12-20") -> String {
        name(view(loop: loop, since: since, workouts).upNext(at: day(date)))
    }

    @Test func goesThroughTheLoopAndStartsAgain() {
        #expect(next(["A", "B", "C"], []) == "train A")
        #expect(next(["A", "B", "C"], ["A 2026-12-01"]) == "train B")
        #expect(next(["A", "B", "C"], ["A 2026-12-01", "B 2026-12-02", "C 2026-12-04"]) == "train A")
        #expect(next(["A", "B", "C"], ["A 2026-12-01", "B 2026-12-02", "C 2026-12-04", "A 2026-12-07"]) == "train B")
    }

    @Test func nextStaysNextAcrossWeeksAndGaps() {
        #expect(next(["A", "B"], ["A 2026-10-01"], on: "2026-12-20") == "train B")
    }

    @Test func trainingOutOfOrderTicksOffThatPlace() {
        #expect(next(["A", "B", "C"], ["C 2026-12-01"]) == "train A")
        #expect(next(["A", "B", "C"], ["C 2026-12-01", "A 2026-12-02"]) == "train B")
        #expect(next(["A", "B", "C"], ["C 2026-12-01", "A 2026-12-02", "B 2026-12-03"]) == "train A")
    }

    @Test func aRepeatedRoutineTicksOffOnePlaceAtATime() {
        #expect(next(["A", "B", "A", "C"], ["A 2026-12-01", "B 2026-12-02"]) == "train A")
        #expect(next(["A", "B", "A", "C"], ["A 2026-12-01", "A 2026-12-02"]) == "train B")
        #expect(next(["A", "B", "A", "C"], ["A 2026-12-01", "A 2026-12-02", "B 2026-12-03"]) == "train C")
    }

    @Test func otherWorkoutsDoNotMoveTheLoop() {
        #expect(next(["A", "B"], ["A 2026-12-01", "A 2026-12-02", "free 2026-12-03", "D 2026-12-04"]) == "train B")
        #expect(view(loop: ["A", "B"], perWeek: 3, ["A 2026-12-14", "D 2026-12-15", "free 2026-12-16"]).progress(inWeekOf: day("2026-12-17"))
            == WeekProgress(done: 2, planned: 3, extra: 1))
    }

    @Test func workoutsBeforeTheStartDoNotCount() {
        #expect(next(["A", "B"], ["A 2026-12-01"], since: "2026-12-02") == "train A")
    }

    @Test func aRestDayIsOneDayOffAfterTheWorkoutBeforeIt() {
        let loop = ["A", "B", "rest", "C", "rest", "rest"]
        let ab = ["A 2026-12-07", "B 2026-12-08"]
        #expect(next(loop, ab, on: "2026-12-08") == "trained, then C 2026-12-10")
        #expect(next(loop, ab, on: "2026-12-09") == "rest, then C 2026-12-10")
        #expect(next(loop, ab, on: "2026-12-10") == "train C")
        #expect(next(loop, ["A 2026-12-07"], on: "2026-12-07") == "trained, then B")
        // Rest at the end of the loop comes before the next round, but not before the very first one.
        #expect(next(loop, ab + ["C 2026-12-10"], on: "2026-12-12") == "rest, then A 2026-12-13")
        #expect(next(loop, ab + ["C 2026-12-10"], on: "2026-12-13") == "train A")
        #expect(next(loop, []) == "train A")
        #expect(next(loop, ab + ["C 2026-12-09"], on: "2026-12-09") == "trained, then A 2026-12-12") // trained through a rest day
    }

    @Test func emptyOrOnlyRestHasNothingNext() {
        #expect(next(["rest", "rest"], []) == "nothing")
        #expect(name(view(loop: ["A"], archived: ["A"]).upNext(at: day("2026-12-07"))) == "nothing")
        #expect(next(["A"], ["A 2026-12-07"], on: "2026-12-08") == "train A")
    }

    @Test func showsTheRoundInProgress() {
        let r = view(loop: ["A", "rest", "B"], ["A 2026-12-01", "B 2026-12-02", "A 2026-12-07"]).rotation
        #expect(r.places.map(\.doneBy?.id) == ["s2", nil, nil])
        #expect(r.next == 2)
    }
}
