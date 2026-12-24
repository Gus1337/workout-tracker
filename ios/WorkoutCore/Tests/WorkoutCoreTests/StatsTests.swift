import Foundation
import Testing
@testable import WorkoutCore

@Suite struct StatsTests {
    let v = DataView(utc: fixture())
    let now = day("2026-12-09")

    /// The fixture plus a one-set workout on each of these days.
    private func view(_ days: String...) -> DataView {
        DataView(utc: fixture(sessions: days.map { Session(id: $0, startedAt: "\($0)T10:00:00Z") }, sets: days.map { set($0, "bench", 100, 5) }))
    }

    // MARK: Totals

    @Test func totalsCountEveryLoggedSet() {
        // 100 × 5 + 102.5 × 5 + 20 × 10 + 105 × 3
        #expect(v.totals(at: now) == TrainingTotals(workouts: 3, thisMonth: 3, sets: 4, liftedKg: 1527.5))
        #expect(view("2026-11-30").totals(at: now).thisMonth == 3)
        #expect(DataView(utc: Snapshot()).totals(at: now) == TrainingTotals())
    }

    /// The same workouts as All Workouts lists.
    @Test func totalsIncludeUndatedWorkoutsButNotEmptyOnes() {
        let v = DataView(utc: fixture(
            sessions: [Session(id: "undated"), Session(id: "empty", startedAt: "2026-12-08T10:00:00Z")], sets: [set("undated", "bench", 10, 1)]))
        #expect(v.totals(at: now) == TrainingTotals(workouts: 4, thisMonth: 3, sets: 5, liftedKg: 1537.5))
        #expect(v.workoutsByWeek.reduce(0) { $0 + $1.sessions.count } == 4)
    }

    @Test func largeTotalsNeverUseADecimalPointForThousands() {
        #expect(Format.total(179_662.4) == "179\u{202F}662")
        #expect(Format.total(1_234_567) == "1\u{202F}234\u{202F}567")
        #expect(Format.total(950) == "950")
    }

    // MARK: Streak

    @Test func theStreakCountsWeeksInARow() {
        #expect(v.weekStreak(at: now) == WeekStreak(current: 2, best: 2))
        #expect(view("2026-11-29", "2026-11-23").weekStreak(at: now) == WeekStreak(current: 3, best: 3)) // two in one week
        #expect(DataView(utc: Snapshot()).weekStreak(at: now) == WeekStreak())
    }

    @Test func aWeekOnlyEndsTheStreakOnceItIsOver() {
        #expect(v.weekStreak(at: day("2026-12-20")).current == 2) // Sunday of the week after
        #expect(v.weekStreak(at: day("2026-12-21")) == WeekStreak(current: 0, best: 2))
    }

    @Test func aMissedWeekStartsTheStreakOver() {
        let v = view("2026-11-02", "2026-11-09", "2026-11-16") // nothing in the week of 23 Nov
        #expect(v.weekStreak(at: now) == WeekStreak(current: 2, best: 3))
    }

    @Test func aWorkoutDatedAheadDoesNotCountYet() {
        #expect(view("2026-12-15", "2026-12-22").weekStreak(at: now) == WeekStreak(current: 2, best: 2))
        #expect(view("2026-12-10").activity(weeks: 1, at: now)[0].days.map(\.sets) == [1, 0, 0])
    }

    /// Weeks are an hour shorter or longer when the clocks change.
    @Test func theStreakRunsAcrossClockChangesAndNewYear() {
        var calendar = utc
        calendar.timeZone = TimeZone(identifier: "Europe/Copenhagen")!
        let monday = day("2026-10-05")
        let ids = (0..<30).map { "w\($0)" }
        var s = Snapshot()
        s.sessions = ids.enumerated().map { Session(id: $1, startedAt: Timestamp.string(calendar.date(byAdding: .weekOfYear, value: $0, to: monday)!)) }
        s.setLogs = ids.map { set($0, "bench", 100, 5) }
        let v = DataView(s, calendar: calendar)
        let last = calendar.date(byAdding: .weekOfYear, value: 29, to: monday)!
        #expect(v.weekStreak(at: last) == WeekStreak(current: 30, best: 30))
        #expect(v.activity(weeks: 30, at: last).allSatisfy { $0.days.first?.sets == 1 })
    }

    // MARK: Activity

    @Test func activityEndsToday() {
        let weeks = v.activity(weeks: 53, at: now)
        #expect(weeks.count == 53)
        #expect(weeks.dropLast().allSatisfy { $0.days.count == 7 })
        #expect(weeks.last?.start == Timestamp.date("2026-12-07T00:00:00Z"))
        #expect(weeks.last?.days.map(\.sets) == [1, 0, 0]) // Monday to Wednesday
        #expect(weeks[51].days.map(\.sets) == [0, 1, 0, 2, 0, 0, 0])
        #expect(v.activity(weeks: 1, at: now).flatMap(\.days).map(\.sets) == [1, 0, 0])
    }

    @Test func activityIsShadedAgainstTheBusiestDay() {
        // 8 sets on Tuesday, over two workouts, next to 1 on Monday.
        let v = DataView(utc: fixture(
            sessions: [Session(id: "a", startedAt: "2026-12-08T08:00:00Z"), Session(id: "b", startedAt: "2026-12-08T18:00:00Z")],
            sets: (1...5).map { set("a", "bench", 100, 5, n: $0) } + (1...3).map { set("b", "curl", 20, 10, n: $0) }))
        let week = v.activity(weeks: 1, at: now)[0]
        #expect(week.days.map(\.sets) == [1, 8, 0])
        #expect(week.days.map(\.level) == [1, 4, 0])
        #expect(DataView(utc: Snapshot()).activity(weeks: 2, at: now).flatMap(\.days).allSatisfy { $0.level == 0 })
    }

    @Test func recentWorkoutsAreNewestFirst() {
        #expect(v.recentWorkouts(2).map(\.id) == ["free2", "free1"])
        #expect(v.recentWorkouts(10).count == 3)
    }
}
