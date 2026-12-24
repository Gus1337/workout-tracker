import Foundation

/// One write waiting to be confirmed by Supabase.
public struct Op: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case upsert, delete }

    /// Changes whenever the write is replaced by a newer one to the same row.
    public var token: UUID
    public var kind: Kind
    public var row: Row
    public var attempts = 0
    /// Set when Supabase rejected the write for good. Kept until it succeeds or the user discards it.
    public var error: String?

    init(_ kind: Kind, _ row: Row) {
        token = UUID()
        self.kind = kind
        self.row = row
    }
}

public enum Row: Codable, Equatable, Sendable {
    case exercise(Exercise)
    case mesocycle(Mesocycle)
    case workoutDay(WorkoutDay)
    case dayExercise(DayExercise)
    case session(Session)
    case setLog(SetLog)
    case gym(Gym)
    case sessionExercise(SessionExercise)
    case settings(Settings)

    public var table: String {
        switch self {
        case .exercise: "exercises"
        case .mesocycle: "mesocycles"
        case .workoutDay: "workout_days"
        case .dayExercise: "day_exercises"
        case .session: "sessions"
        case .setLog: "set_logs"
        case .gym: "gyms"
        case .sessionExercise: "session_exercises"
        case .settings: "user_settings"
        }
    }

    public var id: String {
        switch self {
        case .exercise(let r): r.id
        case .mesocycle(let r): r.id
        case .workoutDay(let r): r.id
        case .dayExercise(let r): r.id
        case .session(let r): r.id
        case .setLog(let r): r.id
        case .gym(let r): r.id
        case .sessionExercise(let r): r.id
        case .settings: "settings"
        }
    }

    /// The column an upsert matches on.
    public var conflictColumn: String {
        if case .settings = self { "user_id" } else { "id" }
    }

    /// The row as Supabase expects it.
    public var payload: any Encodable & Sendable {
        switch self {
        case .exercise(let r): r
        case .mesocycle(let r): r
        case .workoutDay(let r): r
        case .dayExercise(let r): r
        case .session(let r): r
        case .setLog(let r): r
        case .gym(let r): r
        case .sessionExercise(let r): r
        case .settings(let r): r
        }
    }

    func isSameRow(as other: Row) -> Bool { table == other.table && id == other.id }
}
