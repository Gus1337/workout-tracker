import Foundation

// Row shapes as stored on the phone and in Supabase (user_id omitted: the DB fills it in).
//
// Rows with optional columns write encode(to:) by hand. Swift's generated version leaves nil
// out of the JSON, so clearing a column (e.g. a workout's gym) would never reach Supabase.
//
// Timestamps stay ISO strings, exactly as Supabase returns them, so they round-trip unchanged.

public struct Exercise: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// Machine / brand / gym, e.g. "Hammer Strength". "" when none. Part of the unique key.
    public var variant: String
    /// Home gym, or nil for any gym. The list can be filtered on it.
    public var gymId: String?
    /// Hidden from the library and pickers; history is kept.
    public var archived: Bool
    public var primaryMuscle: String
    public var secondaryMuscle: String?
    public var weightStep: Double
    /// nil = use the default from settings.
    public var restSeconds: Int?
    /// The catalogue entry this is a version of, for its picture and steps. Several may share one.
    public var catalogueId: String?

    public init(
        id: String = RowID.new(), name: String = "", variant: String = "", gymId: String? = nil, archived: Bool = false,
        primaryMuscle: String = "Chest", secondaryMuscle: String? = nil, weightStep: Double = 2.5, restSeconds: Int? = nil,
        catalogueId: String? = nil
    ) {
        self.id = id
        self.name = name
        self.variant = variant
        self.gymId = gymId
        self.archived = archived
        self.primaryMuscle = primaryMuscle
        self.secondaryMuscle = secondaryMuscle
        self.weightStep = weightStep
        self.restSeconds = restSeconds
        self.catalogueId = catalogueId
    }

    /// "Chest press · Hammer Strength", or just the name when there is no variant.
    public var label: String { variant.isEmpty ? name : "\(name) · \(variant)" }

    enum CodingKeys: String, CodingKey {
        case id, name, variant, archived
        case gymId = "gym_id"
        case primaryMuscle = "primary_muscle"
        case secondaryMuscle = "secondary_muscle"
        case weightStep = "weight_step"
        case restSeconds = "rest_seconds"
        case catalogueId = "catalogue_id"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(variant, forKey: .variant)
        try c.encode(gymId, forKey: .gymId)
        try c.encode(archived, forKey: .archived)
        try c.encode(primaryMuscle, forKey: .primaryMuscle)
        try c.encode(secondaryMuscle, forKey: .secondaryMuscle)
        try c.encode(weightStep, forKey: .weightStep)
        try c.encode(restSeconds, forKey: .restSeconds)
        try c.encode(catalogueId, forKey: .catalogueId)
    }
}

/// A workout you made yourself. It is a template: starting it copies its exercises into the
/// session, so later edits don't change past workouts.
public struct Routine: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var position: Int
    /// Hidden from the list and the schedule; its workouts are kept.
    public var archived: Bool

    public init(id: String = RowID.new(), name: String, position: Int, archived: Bool = false) {
        self.id = id
        self.name = name
        self.position = position
        self.archived = archived
    }
}

public struct RoutineExercise: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var routineId: String
    public var exerciseId: String
    public var position: Int
    public var targetSets: Int
    public var repMin: Int
    public var repMax: Int

    public init(id: String = RowID.new(), routineId: String, exerciseId: String, position: Int, targetSets: Int = 3, repMin: Int = 5, repMax: Int = 10) {
        self.id = id
        self.routineId = routineId
        self.exerciseId = exerciseId
        self.position = position
        self.targetSets = targetSets
        self.repMin = repMin
        self.repMax = repMax
    }

    enum CodingKeys: String, CodingKey {
        case id, position
        case routineId = "routine_id"
        case exerciseId = "exercise_id"
        case targetSets = "target_sets"
        case repMin = "rep_min"
        case repMax = "rep_max"
    }
}

/// How the schedule decides what to train.
public enum ScheduleMode: String, Codable, CaseIterable, Sendable { case week, rotation }

/// One line of the schedule. Both modes keep their own lines, so switching loses nothing.
///
/// week:     `position` is the weekday, 1 = Monday. A day without a line is a rest day.
/// rotation: `position` is the place in the loop. No routine = a rest day.
public struct ScheduleEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var kind: ScheduleMode
    public var position: Int
    public var routineId: String?

    public init(id: String = RowID.new(), kind: ScheduleMode, position: Int, routineId: String?) {
        self.id = id
        self.kind = kind
        self.position = position
        self.routineId = routineId
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, position
        case routineId = "routine_id"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(position, forKey: .position)
        try c.encode(routineId, forKey: .routineId)
    }
}

public struct Gym: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String

    public init(id: String = RowID.new(), name: String) {
        self.id = id
        self.name = name
    }
}

/// One workout. Which week it belongs to follows from its date.
public struct Session: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    /// nil for a freestyle workout.
    public var routineId: String?
    public var gymId: String?
    public var startedAt: String?
    public var finishedAt: String?

    public init(id: String = RowID.new(), routineId: String? = nil, gymId: String? = nil, startedAt: String? = nil, finishedAt: String? = nil) {
        self.id = id
        self.routineId = routineId
        self.gymId = gymId
        self.startedAt = startedAt
        self.finishedAt = finishedAt
    }

    /// A workout without a routine: exercises are added on the fly.
    public var isFreestyle: Bool { routineId == nil }

    enum CodingKeys: String, CodingKey {
        case id
        case routineId = "routine_id"
        case gymId = "gym_id"
        case startedAt = "started_at"
        case finishedAt = "finished_at"
    }

    /// App versions before routines wrote the day of a mesocycle instead. Those days became
    /// routines with the same id.
    private enum OldKeys: String, CodingKey { case workoutDayId = "workout_day_id" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        routineId = try c.decodeIfPresent(String.self, forKey: .routineId)
            ?? decoder.container(keyedBy: OldKeys.self).decodeIfPresent(String.self, forKey: .workoutDayId)
        gymId = try c.decodeIfPresent(String.self, forKey: .gymId)
        startedAt = try c.decodeIfPresent(String.self, forKey: .startedAt)
        finishedAt = try c.decodeIfPresent(String.self, forKey: .finishedAt)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(routineId, forKey: .routineId)
        try c.encode(gymId, forKey: .gymId)
        try c.encode(startedAt, forKey: .startedAt)
        try c.encode(finishedAt, forKey: .finishedAt)
    }
}

/// An exercise of a workout: its order, and its targets when it came from a routine.
public struct SessionExercise: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var sessionId: String
    public var exerciseId: String
    public var position: Int
    public var targetSets: Int?
    public var repMin: Int?
    public var repMax: Int?

    public init(
        id: String = RowID.new(), sessionId: String, exerciseId: String, position: Int, targetSets: Int? = nil, repMin: Int? = nil, repMax: Int? = nil
    ) {
        self.id = id
        self.sessionId = sessionId
        self.exerciseId = exerciseId
        self.position = position
        self.targetSets = targetSets
        self.repMin = repMin
        self.repMax = repMax
    }

    enum CodingKeys: String, CodingKey {
        case id, position
        case sessionId = "session_id"
        case exerciseId = "exercise_id"
        case targetSets = "target_sets"
        case repMin = "rep_min"
        case repMax = "rep_max"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(sessionId, forKey: .sessionId)
        try c.encode(exerciseId, forKey: .exerciseId)
        try c.encode(position, forKey: .position)
        try c.encode(targetSets, forKey: .targetSets)
        try c.encode(repMin, forKey: .repMin)
        try c.encode(repMax, forKey: .repMax)
    }
}

public struct SetLog: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var sessionId: String
    public var exerciseId: String
    public var setNumber: Int
    public var weightKg: Double
    public var reps: Int
    public var loggedAt: String?

    public init(id: String, sessionId: String, exerciseId: String, setNumber: Int, weightKg: Double, reps: Int, loggedAt: String? = nil) {
        self.id = id
        self.sessionId = sessionId
        self.exerciseId = exerciseId
        self.setNumber = setNumber
        self.weightKg = weightKg
        self.reps = reps
        self.loggedAt = loggedAt
    }

    /// Heavier, or same weight for more reps.
    public func beats(_ other: SetLog?) -> Bool { change(from: other)?.isGain ?? false }

    /// nil when both are equal, or there is nothing to compare with.
    public func change(from other: SetLog?) -> SetChange? {
        guard let other else { return nil }
        if weightKg != other.weightKg { return .weight(weightKg - other.weightKg) }
        return reps == other.reps ? nil : .reps(reps - other.reps)
    }

    enum CodingKeys: String, CodingKey {
        case id, reps
        case sessionId = "session_id"
        case exerciseId = "exercise_id"
        case setNumber = "set_number"
        case weightKg = "weight_kg"
        case loggedAt = "logged_at"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(sessionId, forKey: .sessionId)
        try c.encode(exerciseId, forKey: .exerciseId)
        try c.encode(setNumber, forKey: .setNumber)
        try c.encode(weightKg, forKey: .weightKg)
        try c.encode(reps, forKey: .reps)
        try c.encode(loggedAt, forKey: .loggedAt)
    }
}

extension [SetLog] {
    /// Heaviest weight, then most reps.
    public var top: SetLog? { reduce(nil) { best, s in best == nil || s.beats(best) ? s : best } }
}

/// One row per user in user_settings, keyed by user_id (not by an id column).
public struct Settings: Codable, Hashable, Sendable {
    public var restSeconds: Int
    /// nil when saved by an app version from before the schedule. The schedule columns are then left
    /// out of a write, so it can't reset what Supabase has.
    public var scheduleMode: ScheduleMode?
    /// Workouts per week to aim for in a rotation, which has no week of its own.
    public var rotationPerWeek: Int
    /// Workouts before this don't count toward the current round of the rotation.
    public var rotationSince: String?

    public init(restSeconds: Int = 120, scheduleMode: ScheduleMode? = .week, rotationPerWeek: Int = 4, rotationSince: String? = nil) {
        self.restSeconds = restSeconds
        self.scheduleMode = scheduleMode
        self.rotationPerWeek = rotationPerWeek
        self.rotationSince = rotationSince
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case restSeconds = "rest_seconds"
        case scheduleMode = "schedule_mode"
        case rotationPerWeek = "rotation_per_week"
        case rotationSince = "rotation_since"
    }

    /// Settings saved by an older app version only have the rest time.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            restSeconds: try c.decode(Int.self, forKey: .restSeconds),
            scheduleMode: try c.decodeIfPresent(ScheduleMode.self, forKey: .scheduleMode),
            rotationPerWeek: try c.decodeIfPresent(Int.self, forKey: .rotationPerWeek) ?? 4,
            rotationSince: try c.decodeIfPresent(String.self, forKey: .rotationSince))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(restSeconds, forKey: .restSeconds)
        guard let scheduleMode else { return }
        try c.encode(scheduleMode, forKey: .scheduleMode)
        try c.encode(rotationPerWeek, forKey: .rotationPerWeek)
        try c.encode(rotationSince, forKey: .rotationSince)
    }
}

/// A full copy of the user's data.
public struct Snapshot: Codable, Equatable, Sendable {
    public var exercises: [Exercise] = []
    public var routines: [Routine] = []
    public var routineExercises: [RoutineExercise] = []
    public var schedule: [ScheduleEntry] = []
    public var sessions: [Session] = []
    public var setLogs: [SetLog] = []
    public var gyms: [Gym] = []
    public var sessionExercises: [SessionExercise] = []
    public var settings: Settings?

    public init() {}

    /// Tables this copy was saved without (by an older app version) are empty until the next download.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func rows<R: Decodable>(_ key: CodingKeys) throws -> [R] { try c.decodeIfPresent([R].self, forKey: key) ?? [] }
        exercises = try rows(.exercises)
        routines = try rows(.routines)
        routineExercises = try rows(.routineExercises)
        schedule = try rows(.schedule)
        sessions = try rows(.sessions)
        setLogs = try rows(.setLogs)
        gyms = try rows(.gyms)
        sessionExercises = try rows(.sessionExercises)
        settings = try c.decodeIfPresent(Settings.self, forKey: .settings)
    }

    public mutating func apply(_ op: Op) {
        switch op.row {
        case .exercise(let r): Self.put(r, op.kind, in: &exercises)
        case .routine(let r): Self.put(r, op.kind, in: &routines)
        case .routineExercise(let r): Self.put(r, op.kind, in: &routineExercises)
        case .scheduleEntry(let r): Self.put(r, op.kind, in: &schedule)
        case .session(let r): Self.put(r, op.kind, in: &sessions)
        case .setLog(let r): Self.put(r, op.kind, in: &setLogs)
        case .gym(let r): Self.put(r, op.kind, in: &gyms)
        case .sessionExercise(let r): Self.put(r, op.kind, in: &sessionExercises)
        case .settings(let s): settings = s
        }
    }

    private static func put<R: Identifiable>(_ row: R, _ kind: Op.Kind, in rows: inout [R]) {
        let i = rows.firstIndex { $0.id == row.id }
        switch (kind, i) {
        case (.upsert, let i?): rows[i] = row
        case (.upsert, nil): rows.append(row)
        case (.delete, let i?): rows.remove(at: i)
        case (.delete, nil): break
        }
    }
}
