import Foundation

/// What every screen reads: the snapshot with unsynced writes applied, plus lookup tables.
/// Immutable; the store builds a new one on every write. All reads are pure functions of it.
/// Ported from src/lib/selectors.ts.
public struct DataView: Sendable {
    public let data: Snapshot
    public let exercise: [String: Exercise]
    public let day: [String: WorkoutDay]
    public let mesocycle: [String: Mesocycle]
    public let session: [String: Session]
    public let gym: [String: Gym]
    private let setsBySession: [String: [SetLog]] // in set order
    private let setsByExercise: [String: [SetLog]]
    private let rowsBySession: [String: [SessionExercise]] // in position order

    public init(_ data: Snapshot) {
        self.data = data
        exercise = Self.byId(data.exercises)
        day = Self.byId(data.workoutDays)
        mesocycle = Self.byId(data.mesocycles)
        session = Self.byId(data.sessions)
        gym = Self.byId(data.gyms)
        setsBySession = Dictionary(grouping: data.setLogs, by: \.sessionId).mapValues { $0.sorted { $0.setNumber < $1.setNumber } }
        setsByExercise = Dictionary(grouping: data.setLogs, by: \.exerciseId)
        rowsBySession = Dictionary(grouping: data.sessionExercises, by: \.sessionId).mapValues { $0.sorted { $0.position < $1.position } }
    }

    private static func byId<R: Identifiable>(_ rows: [R]) -> [String: R] where R.ID == String {
        Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }
}

// MARK: - Plan and sets

extension DataView {
    public var activeMesocycle: Mesocycle? { data.mesocycles.first { $0.status == .active } }

    public func days(of mesocycleId: String) -> [WorkoutDay] {
        data.workoutDays.filter { $0.mesocycleId == mesocycleId }.sorted { $0.position < $1.position }
    }

    public func plan(of dayId: String) -> [DayExercise] {
        data.dayExercises.filter { $0.workoutDayId == dayId }.sorted { $0.position < $1.position }
    }

    public func session(day dayId: String, week: Int) -> Session? {
        data.sessions.first { $0.workoutDayId == dayId && $0.week == week }
    }

    public func sets(in sessionId: String?, exercise exerciseId: String? = nil) -> [SetLog] {
        guard let sessionId, let sets = setsBySession[sessionId] else { return [] }
        return exerciseId == nil ? sets : sets.filter { $0.exerciseId == exerciseId }
    }

    public func restSeconds(for e: Exercise) -> Int { e.restSeconds ?? data.settings?.restSeconds ?? 120 }

    /// Sets from the most recent session (any day, any mesocycle) that included this exercise.
    public func lastSets(_ exerciseId: String, excluding sessionId: String? = nil) -> [SetLog] {
        let ids = Set((setsByExercise[exerciseId] ?? []).map(\.sessionId)).subtracting([sessionId].compactMap(\.self))
        let latest = ids.compactMap { session[$0] }.max { rank($0) < rank($1) }
        return sets(in: latest?.id, exercise: exerciseId)
    }

    /// Chronological order of sessions, by start time. Imported sessions have no timestamps: they
    /// sort before everything logged in an app, among themselves by mesocycle → week → day.
    private func rank(_ s: Session) -> (String, Int, Int, Int) {
        (s.startedAt ?? "", s.mesocycleId.flatMap { mesocycle[$0]?.number } ?? 0, s.week ?? 0,
         s.workoutDayId.flatMap { day[$0]?.position } ?? 0)
    }
}

// MARK: - Freestyle

public struct SessionEntry: Equatable, Sendable {
    public let exerciseId: String
    /// nil when the exercise only has sets.
    public let row: SessionExercise?
}

extension DataView {
    /// Exercises of a freestyle session in order. Duplicates (two devices adding the same one
    /// offline) collapse to the first; exercises with sets but no row are appended.
    public func entries(of sessionId: String) -> [SessionEntry] {
        var seen = Set<String>()
        let rows = (rowsBySession[sessionId] ?? []).filter { seen.insert($0.exerciseId).inserted }
        let extra = sets(in: sessionId).filter { seen.insert($0.exerciseId).inserted }
        return rows.map { SessionEntry(exerciseId: $0.exerciseId, row: $0) } + extra.map { SessionEntry(exerciseId: $0.exerciseId, row: nil) }
    }

    /// The unfinished freestyle session to resume, if any (the latest one).
    public var openFreestyle: Session? {
        data.sessions.filter { $0.isFreestyle && $0.finishedAt == nil }.max { ($0.startedAt ?? "") < ($1.startedAt ?? "") }
    }

    /// The gym of the most recent session that had one: the default for a new workout.
    public var lastGymId: String? {
        data.sessions.filter { $0.gymId.map { gym[$0] != nil } ?? false }
            .max { ($0.startedAt ?? "") < ($1.startedAt ?? "") }?.gymId
    }
}

// MARK: - Weeks and slots

public struct Slot: Equatable, Sendable {
    public let mesocycle: Mesocycle
    public let day: WorkoutDay
    public let week: Int
}

public enum SlotState: Sendable { case done, next, skipped, upcoming }

extension DataView {
    /// A session only counts once it has at least one logged set.
    public func isDone(_ s: Session?) -> Bool { !sets(in: s?.id).isEmpty }

    /// The slot right after the latest logged planned session in the active mesocycle. Earlier
    /// empty slots count as skipped. nil when the mesocycle is complete.
    public var nextSlot: Slot? {
        guard let meso = activeMesocycle else { return nil }
        let days = days(of: meso.id)
        guard let first = days.first else { return nil }
        // Freestyle sessions have no slot, so they never move "Next" or mark slots skipped.
        let done = data.sessions.compactMap { s -> (Int, Int)? in
            guard s.mesocycleId == meso.id, let week = s.week, isDone(s),
                  let i = days.firstIndex(where: { $0.id == s.workoutDayId }) else { return nil }
            return (week, i)
        }
        guard let (week, i) = done.max(by: <) else { return Slot(mesocycle: meso, day: first, week: 1) }
        if i + 1 < days.count { return Slot(mesocycle: meso, day: days[i + 1], week: week) }
        return week < meso.weeks ? Slot(mesocycle: meso, day: first, week: week + 1) : nil
    }

    /// The week the user is in: the next slot's, or the last week once the mesocycle is complete.
    public func currentWeek(of meso: Mesocycle) -> Int {
        guard let next = nextSlot, next.mesocycle.id == meso.id else { return meso.weeks }
        return next.week
    }

    public func state(of day: WorkoutDay, week: Int, in meso: Mesocycle) -> SlotState {
        if isDone(session(day: day.id, week: week)) { return .done }
        guard let next = nextSlot, next.mesocycle.id == meso.id else { return .skipped }
        if next.day.id == day.id && next.week == week { return .next }
        return (week, day.position) < (next.week, next.day.position) ? .skipped : .upcoming
    }

    /// Logged sessions of one week, including freestyle sessions that count toward it.
    public func sessions(in mesocycleId: String, week: Int) -> [Session] {
        data.sessions.filter { $0.mesocycleId == mesocycleId && $0.week == week && isDone($0) }
    }
}

// MARK: - Volume

public struct MuscleVolume: Equatable, Sendable {
    public let muscle: String
    public var logged = 0.0
    public var planned = 0.0
}

public let knownMuscles = ["Back", "Biceps", "Triceps", "Chest", "Shoulders", "Quads", "Hamstrings", "Glutes", "Calves", "Core"]

extension DataView {
    /// Sets per muscle for one week: primary muscle counts 1 set, secondary 0.5.
    public func volume(of meso: Mesocycle, week: Int) -> [MuscleVolume] {
        var tally: [String: MuscleVolume] = [:]
        func add(_ exerciseId: String, _ field: WritableKeyPath<MuscleVolume, Double>, _ sets: Double) {
            guard let e = exercise[exerciseId] else { return }
            tally[e.primaryMuscle, default: MuscleVolume(muscle: e.primaryMuscle)][keyPath: field] += sets
            if let m = e.secondaryMuscle, !m.isEmpty {
                tally[m, default: MuscleVolume(muscle: m)][keyPath: field] += sets * 0.5
            }
        }
        for p in days(of: meso.id).flatMap({ plan(of: $0.id) }) { add(p.exerciseId, \.planned, Double(p.targetSets)) }
        for set in sessions(in: meso.id, week: week).flatMap({ sets(in: $0.id) }) { add(set.exerciseId, \.logged, 1) }
        func rank(_ m: String) -> Int { knownMuscles.firstIndex(of: m) ?? .max }
        return tally.values.sorted { (rank($0.muscle), $0.muscle) < (rank($1.muscle), $1.muscle) }
    }
}

// MARK: - Progress

/// Which span progress is measured over: one mesocycle, or all of history.
public enum ProgressRange: String, CaseIterable, Sendable { case mesocycle, lifetime }

/// One point of progress. Sessions in a mesocycle are bucketed per (mesocycle, week); a
/// freestyle session outside any mesocycle is its own bucket, with mesocycle and week nil.
public struct WeekTop: Equatable, Identifiable, Sendable {
    public let id: String
    public let mesocycle: Mesocycle?
    public let week: Int?
    /// Earliest start time in the bucket (nil for imported history).
    public var at: String?
    public var top: SetLog
    /// All sets of the exercise in the session the top set came from.
    public var sets: [SetLog]
}

extension DataView {
    /// Every week (or unattached freestyle session) the exercise was trained, oldest first, with
    /// the best top set of that bucket (an exercise can appear on several days).
    public func lifetimeTops(_ exerciseId: String) -> [WeekTop] {
        var buckets: [String: WeekTop] = [:]
        for set in setsByExercise[exerciseId] ?? [] {
            guard let s = session[set.sessionId] else { continue }
            let meso = s.mesocycleId.flatMap { mesocycle[$0] }
            if s.mesocycleId != nil && meso == nil { continue }
            let key = meso.map { "\($0.id):\(s.week ?? 0)" } ?? "free:\(s.id)"
            var bucket = buckets[key] ?? WeekTop(id: key, mesocycle: meso, week: meso == nil ? nil : s.week, at: s.startedAt, top: set, sets: [])
            if bucket.sets.isEmpty || set.beats(bucket.top) {
                bucket.top = set
                bucket.sets = sets(in: s.id, exercise: exerciseId)
            }
            bucket.at = [bucket.at, s.startedAt].compactMap(\.self).min()
            buckets[key] = bucket
        }
        func rank(_ t: WeekTop) -> (String, Int, Int) { (t.at ?? "", t.mesocycle?.number ?? 0, t.week ?? 0) }
        return buckets.values.sorted { rank($0) < rank($1) }
    }

    /// The weeks of one mesocycle, in week order.
    public func weeklyTops(_ exerciseId: String, in mesocycleId: String) -> [WeekTop] {
        lifetimeTops(exerciseId).filter { $0.mesocycle?.id == mesocycleId }.sorted { ($0.week ?? 0) < ($1.week ?? 0) }
    }

    public func tops(_ exerciseId: String, over range: ProgressRange, in meso: Mesocycle) -> [WeekTop] {
        range == .lifetime ? lifetimeTops(exerciseId) : weeklyTops(exerciseId, in: meso.id)
    }

    /// Best top set of each mesocycle, oldest first.
    public func bestPerMesocycle(_ exerciseId: String) -> [WeekTop] {
        var best: [WeekTop] = []
        for t in lifetimeTops(exerciseId) where t.mesocycle != nil {
            if let i = best.firstIndex(where: { $0.mesocycle?.id == t.mesocycle?.id }) {
                if t.top.beats(best[i].top) { best[i] = t }
            } else {
                best.append(t)
            }
        }
        return best
    }

    /// The mesocycle to chart: the active one if it has data, else the latest one that does.
    public func progressMesocycle(_ exerciseId: String) -> Mesocycle? {
        let tops = lifetimeTops(exerciseId)
        if let active = activeMesocycle, tops.contains(where: { $0.mesocycle?.id == active.id }) { return active }
        return tops.last { $0.mesocycle != nil }?.mesocycle ?? activeMesocycle
    }

    /// Of the given exercises, the one with the biggest top-weight gain over the range.
    public func topMover(_ exercises: [Exercise], over range: ProgressRange, in meso: Mesocycle) -> (exercise: Exercise, delta: Double)? {
        var best: (exercise: Exercise, delta: Double)?
        for e in exercises {
            let delta = tops(e.id, over: range, in: meso).weightChange
            if delta > (best?.delta ?? 0) { best = (e, delta) }
        }
        return best
    }

    /// Exercises listed on Stats: the active plan in order, then (alphabetically) anything else
    /// trained in this mesocycle's freestyle sessions, or for lifetime anything ever trained.
    public func statsExercises(for meso: Mesocycle, over range: ProgressRange) -> [Exercise] {
        var seen = Set<String>()
        let planned = days(of: meso.id).flatMap { plan(of: $0.id) }
            .filter { seen.insert($0.exerciseId).inserted }.compactMap { exercise[$0.exerciseId] }
        let extra = data.exercises.filter { e in
            guard !seen.contains(e.id), let sets = setsByExercise[e.id] else { return false }
            return range == .lifetime || sets.contains { session[$0.sessionId]?.mesocycleId == meso.id }
        }
        return planned + extra.sorted { $0.label.localizedCompare($1.label) == .orderedAscending }
    }
}

extension [WeekTop] {
    /// Best top set ever, with the week it happened in.
    public var allTimeBest: WeekTop? {
        reduce(nil) { best, t in best == nil || t.top.beats(best?.top) ? t : best }
    }

    /// Change in top weight from the first to the last logged week.
    public var weightChange: Double {
        guard count > 1, let first, let last else { return 0 }
        return last.top.weightKg - first.top.weightKg
    }
}
