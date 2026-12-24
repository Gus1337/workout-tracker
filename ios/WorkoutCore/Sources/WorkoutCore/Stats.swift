import Foundation

// The numbers on the Overview page of Stats. All of them follow from the logged workouts.

/// Everything ever logged.
public struct TrainingTotals: Equatable, Sendable {
    public var workouts = 0
    /// Workouts of the current calendar month.
    public var thisMonth = 0
    public var sets = 0
    /// Weight times reps, over all sets.
    public var liftedKg = 0.0
}

/// Weeks in a row with at least one workout.
public struct WeekStreak: Equatable, Sendable {
    /// A week without a workout yet doesn't end it until the week is over.
    public var current = 0
    public var best = 0
}

/// One day of the activity grid.
public struct ActivityDay: Equatable, Identifiable, Sendable {
    public let date: Date
    public let sets: Int
    /// 0 = no training, then 1 to 4 by share of the busiest day shown.
    public let level: Int

    public var id: Date { date }
}

/// One column of the activity grid, from Monday. The current week stops at today.
public struct ActivityWeek: Equatable, Identifiable, Sendable {
    public let start: Date
    public let days: [ActivityDay]

    public var id: Date { start }
}

extension DataView {
    public func totals(at now: Date) -> TrainingTotals {
        var totals = TrainingTotals()
        for s in data.sessions where isDone(s) {
            let sets = sets(in: s.id)
            totals.workouts += 1
            if let date = date[s.id], calendar.isDate(date, equalTo: now, toGranularity: .month) { totals.thisMonth += 1 }
            totals.sets += sets.count
            totals.liftedKg += sets.reduce(0) { $0 + $1.weightKg * Double($1.reps) }
        }
        return totals
    }

    public func weekStreak(at now: Date) -> WeekStreak {
        let thisWeek = weekStart(now)
        // A workout can be dated ahead; those weeks haven't happened yet.
        let weeks = Set(trained.map { weekStart(date[$0.id]!) }).filter { $0 <= thisWeek }
        var streak = WeekStreak(), run = 0, previous: Date?
        for week in weeks.sorted() {
            run = previous.map { self.week($0, plus: 1) == week } ?? false ? run + 1 : 1
            streak.best = max(streak.best, run)
            previous = week
        }
        if let previous, previous >= week(thisWeek, plus: -1) { streak.current = run }
        return streak
    }

    /// The given number of weeks up to today, oldest first.
    public func activity(weeks count: Int, at now: Date) -> [ActivityWeek] {
        let today = calendar.startOfDay(for: now), thisWeek = weekStart(now)
        let first = week(thisWeek, plus: 1 - count)
        var sets: [Date: Int] = [:]
        for s in trained {
            let day = calendar.startOfDay(for: date[s.id]!)
            if day >= first, day <= today { sets[day, default: 0] += self.sets(in: s.id).count }
        }
        let busiest = sets.values.max() ?? 1
        return (0..<count).map { i in
            let start = week(first, plus: i)
            let days = (0..<7).map { calendar.date(byAdding: .day, value: $0, to: start)! }.filter { $0 <= today }
            return ActivityWeek(start: start, days: days.map { day in
                let n = sets[day] ?? 0
                return ActivityDay(date: day, sets: n, level: (n * 4 + busiest - 1) / busiest)
            })
        }
    }

    /// The latest workouts, newest first.
    public func recentWorkouts(_ count: Int) -> [Session] { trained.suffix(count).reversed() }

    private func week(_ monday: Date, plus weeks: Int) -> Date { calendar.date(byAdding: .weekOfYear, value: weeks, to: monday)! }
}
