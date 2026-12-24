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
    /// Home gym: the picker lists these first when training there.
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

public struct Mesocycle: Codable, Hashable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable { case active, done }

    public var id: String
    public var number: Int
    public var weeks: Int
    /// "2026-12-14"
    public var startedAt: String?
    public var status: Status

    public init(id: String = RowID.new(), number: Int, weeks: Int, startedAt: String? = nil, status: Status) {
        self.id = id
        self.number = number
        self.weeks = weeks
        self.startedAt = startedAt
        self.status = status
    }

    enum CodingKeys: String, CodingKey {
        case id, number, weeks, status
        case startedAt = "started_at"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(number, forKey: .number)
        try c.encode(weeks, forKey: .weeks)
        try c.encode(startedAt, forKey: .startedAt)
        try c.encode(status, forKey: .status)
    }
}

public struct WorkoutDay: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var mesocycleId: String
    public var position: Int
    public var name: String

    public init(id: String = RowID.new(), mesocycleId: String, position: Int, name: String) {
        self.id = id
        self.mesocycleId = mesocycleId
        self.position = position
        self.name = name
    }

    enum CodingKeys: String, CodingKey {
        case id, position, name
        case mesocycleId = "mesocycle_id"
    }
}

public struct DayExercise: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var workoutDayId: String
    public var exerciseId: String
    public var position: Int
    public var targetSets: Int
    public var repMin: Int
    public var repMax: Int

    public init(id: String = RowID.new(), workoutDayId: String, exerciseId: String, position: Int, targetSets: Int = 3, repMin: Int = 5, repMax: Int = 10) {
        self.id = id
        self.workoutDayId = workoutDayId
        self.exerciseId = exerciseId
        self.position = position
        self.targetSets = targetSets
        self.repMin = repMin
        self.repMax = repMax
    }

    enum CodingKeys: String, CodingKey {
        case id, position
        case workoutDayId = "workout_day_id"
        case exerciseId = "exercise_id"
        case targetSets = "target_sets"
        case repMin = "rep_min"
        case repMax = "rep_max"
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

/// planned:   mesocycle + week + day
/// freestyle: no day; mesocycle + week when it counts toward a mesocycle, else all nil
public struct Session: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var mesocycleId: String?
    public var workoutDayId: String?
    public var week: Int?
    public var gymId: String?
    /// nil for history imported from Excel, which has no dates.
    public var startedAt: String?
    public var finishedAt: String?

    public init(
        id: String = RowID.new(), mesocycleId: String? = nil, workoutDayId: String? = nil, week: Int? = nil,
        gymId: String? = nil, startedAt: String? = nil, finishedAt: String? = nil
    ) {
        self.id = id
        self.mesocycleId = mesocycleId
        self.workoutDayId = workoutDayId
        self.week = week
        self.gymId = gymId
        self.startedAt = startedAt
        self.finishedAt = finishedAt
    }

    /// A session with no plan day: exercises are added on the fly.
    public var isFreestyle: Bool { workoutDayId == nil }

    enum CodingKeys: String, CodingKey {
        case id, week
        case mesocycleId = "mesocycle_id"
        case workoutDayId = "workout_day_id"
        case gymId = "gym_id"
        case startedAt = "started_at"
        case finishedAt = "finished_at"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(mesocycleId, forKey: .mesocycleId)
        try c.encode(workoutDayId, forKey: .workoutDayId)
        try c.encode(week, forKey: .week)
        try c.encode(gymId, forKey: .gymId)
        try c.encode(startedAt, forKey: .startedAt)
        try c.encode(finishedAt, forKey: .finishedAt)
    }
}

/// An exercise added to a freestyle session (its order before any set exists).
public struct SessionExercise: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var sessionId: String
    public var exerciseId: String
    public var position: Int

    public init(id: String = RowID.new(), sessionId: String, exerciseId: String, position: Int) {
        self.id = id
        self.sessionId = sessionId
        self.exerciseId = exerciseId
        self.position = position
    }

    enum CodingKeys: String, CodingKey {
        case id, position
        case sessionId = "session_id"
        case exerciseId = "exercise_id"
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
    public func beats(_ other: SetLog?) -> Bool {
        guard let other else { return false }
        return weightKg > other.weightKg || (weightKg == other.weightKg && reps > other.reps)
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
    public init(restSeconds: Int) { self.restSeconds = restSeconds }
    enum CodingKeys: String, CodingKey { case restSeconds = "rest_seconds" }
}

/// A full copy of the user's data.
public struct Snapshot: Codable, Equatable, Sendable {
    public var exercises: [Exercise] = []
    public var mesocycles: [Mesocycle] = []
    public var workoutDays: [WorkoutDay] = []
    public var dayExercises: [DayExercise] = []
    public var sessions: [Session] = []
    public var setLogs: [SetLog] = []
    public var gyms: [Gym] = []
    public var sessionExercises: [SessionExercise] = []
    public var settings: Settings?

    public init() {}

    public mutating func apply(_ op: Op) {
        switch op.row {
        case .exercise(let r): Self.put(r, op.kind, in: &exercises)
        case .mesocycle(let r): Self.put(r, op.kind, in: &mesocycles)
        case .workoutDay(let r): Self.put(r, op.kind, in: &workoutDays)
        case .dayExercise(let r): Self.put(r, op.kind, in: &dayExercises)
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
