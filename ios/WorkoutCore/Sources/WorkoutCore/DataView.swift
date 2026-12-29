import Foundation

/// What every screen reads: the snapshot with unsynced writes applied, plus lookup tables.
/// Immutable; the store builds a new one on every write. All reads are pure functions of it.
public struct DataView: Sendable {
    public let data: Snapshot
    public let exercise: [String: Exercise]
    public let routine: [String: Routine]
    public let session: [String: Session]
    public let gym: [String: Gym]
    /// Weeks run Monday to Sunday, in the phone's time zone.
    public let calendar: Calendar
    /// Start of each workout that has one.
    public let date: [String: Date]
    /// Workouts with a date and at least one logged set, oldest first.
    let trained: [Session]
    private let setsBySession: [String: [SetLog]] // in set order
    private let setsByExercise: [String: [SetLog]]
    private let rowsBySession: [String: [SessionExercise]] // in position order

    public init(_ data: Snapshot, calendar: Calendar = .trainingWeek) {
        self.data = data
        self.calendar = calendar
        exercise = Self.byId(data.exercises)
        routine = Self.byId(data.routines)
        session = Self.byId(data.sessions)
        gym = Self.byId(data.gyms)
        let setsBySession = Dictionary(grouping: data.setLogs, by: \.sessionId).mapValues { $0.sorted { $0.setNumber < $1.setNumber } }
        self.setsBySession = setsBySession
        let date = Dictionary(data.sessions.compactMap { s in s.startedAt.flatMap(Timestamp.date).map { (s.id, $0) } }, uniquingKeysWith: { $1 })
        self.date = date
        trained = data.sessions.filter { date[$0.id] != nil && setsBySession[$0.id] != nil }
            .sorted { (date[$0.id]!, $0.id) < (date[$1.id]!, $1.id) }
        setsByExercise = Dictionary(grouping: data.setLogs, by: \.exerciseId)
        rowsBySession = Dictionary(grouping: data.sessionExercises, by: \.sessionId).mapValues { $0.sorted { $0.position < $1.position } }
    }

    private static func byId<R: Identifiable>(_ rows: [R]) -> [String: R] where R.ID == String {
        Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }
}

extension Calendar {
    /// The phone's calendar, with weeks starting on Monday.
    public static var trainingWeek: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }
}

extension DataView {
    /// Midnight on the Monday of the week a date is in.
    public func weekStart(_ date: Date) -> Date { calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date }

    /// 1 = Monday … 7 = Sunday
    public func weekday(_ date: Date) -> Int { (calendar.component(.weekday, from: date) + 5) % 7 + 1 }

    /// Workouts of the week a date is in, oldest first.
    public func trained(inWeekOf date: Date) -> [Session] {
        let week = weekStart(date)
        return trained.filter { weekStart(self.date[$0.id]!) == week }
    }
}

// MARK: - Routines and sets

extension DataView {
    public var routines: [Routine] { data.routines.filter { !$0.archived }.sorted { ($0.position, $0.id) < ($1.position, $1.id) } }

    public var archivedRoutines: [Routine] {
        data.routines.filter(\.archived).sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    public func exercises(of routineId: String) -> [RoutineExercise] {
        data.routineExercises.filter { $0.routineId == routineId }.sorted { ($0.position, $0.id) < ($1.position, $1.id) }
    }

    public func sets(in sessionId: String?, exercise exerciseId: String? = nil) -> [SetLog] {
        guard let sessionId, let sets = setsBySession[sessionId] else { return [] }
        return exerciseId == nil ? sets : sets.filter { $0.exerciseId == exerciseId }
    }

    public func restSeconds(for e: Exercise) -> Int { e.restSeconds ?? data.settings?.restSeconds ?? 120 }

    /// Sets from the most recent workout that included this exercise.
    public func lastSets(_ exerciseId: String, excluding sessionId: String? = nil) -> [SetLog] {
        let ids = Set((setsByExercise[exerciseId] ?? []).map(\.sessionId)).subtracting([sessionId].compactMap(\.self))
        let latest = ids.filter { session[$0] != nil }.max { (date[$0] ?? .distantPast, $0) < (date[$1] ?? .distantPast, $1) }
        return sets(in: latest, exercise: exerciseId)
    }
}

// MARK: - Workouts

/// One exercise of a workout, planned or being logged.
public struct WorkoutEntry: Equatable, Identifiable, Sendable {
    public let exerciseId: String
    /// nil when the exercise only has sets.
    public var row: SessionExercise?
    /// Targets, for an exercise that came from a routine.
    public var targetSets: Int?
    public var repMin: Int?
    public var repMax: Int?

    public var id: String { exerciseId }
}

/// Workouts of one calendar week, newest first.
public struct WorkoutWeek: Equatable, Identifiable, Sendable {
    /// The Monday, or nil for workouts without a date.
    public let start: Date?
    public var sessions: [Session]

    public var id: Date? { start }
}

extension DataView {
    /// A session only counts once it has at least one logged set.
    public func isDone(_ s: Session?) -> Bool { !sets(in: s?.id).isEmpty }

    /// Exercises of a workout in order. Duplicates (two devices adding the same one offline)
    /// collapse to the first; exercises with sets but no row are appended, in the order of the
    /// routine (workouts from before routines have no rows).
    public func entries(of sessionId: String) -> [WorkoutEntry] {
        var seen = Set<String>()
        let rows = (rowsBySession[sessionId] ?? []).filter { seen.insert($0.exerciseId).inserted }
        let places = Dictionary((session[sessionId]?.routineId).map(exercises(of:))?.map { ($0.exerciseId, $0.position) } ?? [], uniquingKeysWith: min)
        func rank(_ s: SetLog) -> (Int, String) { (places[s.exerciseId] ?? .max, s.loggedAt ?? "") }
        let extra = sets(in: sessionId).sorted { rank($0) < rank($1) }.filter { seen.insert($0.exerciseId).inserted }
        return rows.map { WorkoutEntry(exerciseId: $0.exerciseId, row: $0, targetSets: $0.targetSets, repMin: $0.repMin, repMax: $0.repMax) }
            + extra.map { WorkoutEntry(exerciseId: $0.exerciseId) }
    }

    /// What a workout of this routine starts with.
    public func entries(ofRoutine routineId: String) -> [WorkoutEntry] {
        exercises(of: routineId).map { WorkoutEntry(exerciseId: $0.exerciseId, targetSets: $0.targetSets, repMin: $0.repMin, repMax: $0.repMax) }
    }

    /// "Upper A", or "Freestyle".
    public func name(of s: Session) -> String { s.routineId.map { routine[$0]?.name ?? "Workout" } ?? "Freestyle" }

    /// The unfinished workout to resume, if any (the latest one). One started from a routine only
    /// counts while it is recent: people forget to finish, and should then get a new workout.
    public func openWorkout(at now: Date) -> Session? {
        data.sessions.filter { $0.finishedAt == nil && ($0.isFreestyle || isRecent($0, at: now)) }
            .max { (date[$0.id] ?? .distantPast) < (date[$1.id] ?? .distantPast) }
    }

    public func openWorkout(ofRoutine id: String, at now: Date) -> Session? {
        data.sessions.filter { $0.routineId == id && $0.finishedAt == nil && isRecent($0, at: now) }
            .max { (date[$0.id] ?? .distantPast) < (date[$1.id] ?? .distantPast) }
    }

    /// Logged to today, or within six hours (a workout can run past midnight). Goes by when sets
    /// were logged, because the workout's own date can be changed to an earlier day.
    private func isRecent(_ s: Session, at now: Date) -> Bool {
        guard let last = sets(in: s.id).compactMap({ $0.loggedAt.flatMap(Timestamp.date) }).max() ?? date[s.id] else { return false }
        return calendar.isDate(last, inSameDayAs: now) || abs(now.timeIntervalSince(last)) < 6 * 3600
    }

    /// Every logged workout, by week, newest first. Those without a date come last.
    public var workoutsByWeek: [WorkoutWeek] {
        var weeks: [WorkoutWeek] = []
        for s in trained.reversed() {
            let start = weekStart(date[s.id]!)
            if weeks.last?.start == start { weeks[weeks.count - 1].sessions.append(s) } else { weeks.append(WorkoutWeek(start: start, sessions: [s])) }
        }
        let undated = data.sessions.filter { date[$0.id] == nil && isDone($0) }
        return undated.isEmpty ? weeks : weeks + [WorkoutWeek(start: nil, sessions: undated)]
    }

    /// The gym of the most recent session that had one: the default for a new workout.
    public var lastGymId: String? {
        data.sessions.filter { $0.gymId.map { gym[$0] != nil } ?? false }
            .max { ($0.startedAt ?? "") < ($1.startedAt ?? "") }?.gymId
    }
}

// MARK: - Volume

public struct MuscleVolume: Equatable, Sendable {
    public let muscle: String
    public var logged = 0.0
    public var planned = 0.0

    /// Planned sets still to do. 0 when it would show as 0: a rotation can plan a fraction of a set.
    public var left: Double { planned - logged < 0.05 ? 0 : planned - logged }
}

/// The sets of a week, split by whether a muscle has had all it was planned.
public struct MuscleWeek: Equatable, Sendable {
    /// Counts no more than what was planned for each muscle, so extra sets for one don't hide what another lacks.
    public var logged = 0.0
    public var planned = 0.0
    /// Most sets left first.
    public var toTrain: [MuscleVolume] = []
    /// Including muscles that were trained but not planned.
    public var done: [MuscleVolume] = []
}

public let knownMuscles = [
    "Back", "Biceps", "Triceps", "Forearms", "Chest", "Shoulders", "Quads", "Hamstrings", "Glutes", "Adductors", "Calves", "Core",
]

extension DataView {
    /// Sets per muscle for the week a date is in, against what the schedule adds up to: primary
    /// muscle counts 1 set, secondary 0.5.
    public func volume(weekOf date: Date) -> [MuscleVolume] {
        var tally: [String: MuscleVolume] = [:]
        func add(_ exerciseId: String, _ field: WritableKeyPath<MuscleVolume, Double>, _ sets: Double) {
            guard let e = exercise[exerciseId] else { return }
            tally[e.primaryMuscle, default: MuscleVolume(muscle: e.primaryMuscle)][keyPath: field] += sets
            if let m = e.secondaryMuscle, !m.isEmpty {
                tally[m, default: MuscleVolume(muscle: m)][keyPath: field] += sets * 0.5
            }
        }
        // A rotation has no week of its own: take its average workout, as often as you aim to train.
        let routines = scheduledRoutines
        let share = scheduleMode == .rotation ? Double(workoutsPerWeek) / Double(max(1, routines.count)) : 1
        for item in routines.flatMap({ exercises(of: $0.id) }) { add(item.exerciseId, \.planned, Double(item.targetSets) * share) }
        for set in trained(inWeekOf: date).flatMap({ sets(in: $0.id) }) { add(set.exerciseId, \.logged, 1) }
        return tally.values.sorted { muscleOrder($0.muscle, $1.muscle) }
    }

    public func muscleWeek(of date: Date) -> MuscleWeek {
        var week = MuscleWeek()
        for volume in volume(weekOf: date) {
            week.logged += min(volume.logged, volume.planned)
            week.planned += volume.planned
            if volume.left > 0 { week.toTrain.append(volume) } else { week.done.append(volume) }
        }
        week.toTrain.sort { $0.left == $1.left ? muscleOrder($0.muscle, $1.muscle) : $0.left > $1.left }
        return week
    }
}

// MARK: - Progress

/// Which span progress is measured over: the last 12 weeks, or all of history.
public enum ProgressRange: String, CaseIterable, Sendable {
    case recent, allTime

    /// The Monday the range starts on.
    func start(at now: Date, calendar: Calendar) -> Date {
        guard self == .recent, let monday = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return .distantPast }
        return calendar.date(byAdding: .weekOfYear, value: -11, to: monday) ?? .distantPast
    }
}

/// One point of progress: the best set of an exercise in one calendar week.
public struct WeekTop: Equatable, Identifiable, Sendable {
    /// The Monday.
    public let week: Date
    /// When the workout with the top set was.
    public var date: Date
    public var top: SetLog
    /// All sets of the exercise in that workout.
    public var sets: [SetLog]

    public var id: Date { week }
}

/// An exercise on Stats with its progress over a range.
public struct Lift: Equatable, Identifiable, Sendable {
    public let exercise: Exercise
    public let tops: [WeekTop]

    public var id: String { exercise.id }
}

extension DataView {
    /// Every week the exercise was trained, oldest first, with its best set (an exercise can be in
    /// several workouts). Workouts without a date can't be placed, so they are left out.
    public func tops(_ exerciseId: String, over range: ProgressRange, at now: Date) -> [WeekTop] {
        let first = range.start(at: now, calendar: calendar)
        var weeks: [Date: WeekTop] = [:]
        for set in setsByExercise[exerciseId] ?? [] {
            guard session[set.sessionId] != nil, let date = date[set.sessionId] else { continue }
            let week = weekStart(date)
            guard week >= first, weeks[week].map({ set.beats($0.top) }) ?? true else { continue }
            weeks[week] = WeekTop(week: week, date: date, top: set, sets: sets(in: set.sessionId, exercise: exerciseId))
        }
        return weeks.values.sorted { $0.week < $1.week }
    }

    /// Of the given exercises, the one with the biggest top-weight gain over the range.
    public func topMover(_ exercises: [Exercise], over range: ProgressRange, at now: Date) -> (exercise: Exercise, delta: Double)? {
        var best: (exercise: Exercise, delta: Double)?
        for e in exercises {
            let delta = tops(e.id, over: range, at: now).weightChange
            if delta > (best?.delta ?? 0) { best = (e, delta) }
        }
        return best
    }

    /// Exercises listed on Stats: those in the schedule in order, then (alphabetically) anything
    /// else trained within the range.
    public func statsExercises(over range: ProgressRange, at now: Date) -> [Exercise] {
        var seen = Set<String>()
        let planned = scheduledRoutines.flatMap { exercises(of: $0.id) }
            .filter { seen.insert($0.exerciseId).inserted }.compactMap { exercise[$0.exerciseId] }
        let first = range.start(at: now, calendar: calendar)
        let extra = data.exercises.filter { e in
            !seen.contains(e.id) && (setsByExercise[e.id] ?? []).contains { date[$0.sessionId].map { weekStart($0) >= first } ?? false }
        }
        return planned + extra.sorted { $0.label.localizedCompare($1.label) == .orderedAscending }
    }

    /// The exercises of Stats, biggest gain first and losses last. Equal ones stay in the order of the schedule.
    public func lifts(over range: ProgressRange, at now: Date) -> [Lift] {
        /// Kilos count before reps.
        func gain(_ lift: Lift) -> (Double, Int) {
            switch lift.tops.change {
            case .weight(let kg): (kg, 0)
            case .reps(let n): (0, n)
            case nil: (0, 0)
            }
        }
        return statsExercises(over: range, at: now).map { Lift(exercise: $0, tops: tops($0.id, over: range, at: now)) }
            .enumerated().sorted { a, b in gain(a.element) == gain(b.element) ? a.offset < b.offset : gain(a.element) > gain(b.element) }
            .map(\.element)
    }
}

extension [WeekTop] {
    /// Best top set ever, with the week it happened in.
    public var allTimeBest: WeekTop? {
        reduce(nil) { best, t in best == nil || t.top.beats(best?.top) ? t : best }
    }

    /// How the top set changed from the first to the last logged week. nil when it didn't, or with one week.
    public var change: SetChange? { count > 1 ? last?.top.change(from: first?.top) : nil }

    /// Change in top weight from the first to the last logged week.
    public var weightChange: Double {
        guard count > 1, let first, let last else { return 0 }
        return last.top.weightKg - first.top.weightKg
    }
}
