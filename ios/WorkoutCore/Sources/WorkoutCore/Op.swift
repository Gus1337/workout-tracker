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
    case routine(Routine)
    case routineExercise(RoutineExercise)
    case scheduleEntry(ScheduleEntry)
    case session(Session)
    case setLog(SetLog)
    case gym(Gym)
    case sessionExercise(SessionExercise)
    case settings(Settings)

    public var table: String {
        switch self {
        case .exercise: "exercises"
        case .routine: "routines"
        case .routineExercise: "routine_exercises"
        case .scheduleEntry: "schedule_entries"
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
        case .routine(let r): r.id
        case .routineExercise(let r): r.id
        case .scheduleEntry(let r): r.id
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
        case .routine(let r): r
        case .routineExercise(let r): r
        case .scheduleEntry(let r): r
        case .session(let r): r
        case .setLog(let r): r
        case .gym(let r): r
        case .sessionExercise(let r): r
        case .settings(let r): r
        }
    }

    func isSameRow(as other: Row) -> Bool { table == other.table && id == other.id }
}

/// A write as found in the outbox file, which an app version from before routines may have saved.
struct SavedOp: Decodable {
    /// nil for a change to a mesocycle or its days: there is nothing left to apply it to.
    let op: Op?

    init(from decoder: Decoder) throws {
        do {
            op = try Op(from: decoder)
        } catch {
            guard let old = try? OldOp(from: decoder) else { throw error }
            guard case .dayExercise(let r) = old.row else {
                op = nil
                return
            }
            // The day became a routine, and its exercises routine exercises, all with the same ids.
            op = Op(old.kind, .routineExercise(RoutineExercise(
                id: r.id, routineId: r.workoutDayId, exerciseId: r.exerciseId, position: r.position,
                targetSets: r.targetSets, repMin: r.repMin, repMax: r.repMax)))
        }
    }

    private struct OldOp: Decodable {
        let kind: Op.Kind
        let row: OldRow
    }

    private enum OldRow: Decodable {
        case mesocycle(Ignored)
        case workoutDay(Ignored)
        case dayExercise(DayExercise)
    }

    private struct Ignored: Decodable {}

    private struct DayExercise: Decodable {
        let id, workoutDayId, exerciseId: String
        let position, targetSets, repMin, repMax: Int

        enum CodingKeys: String, CodingKey {
            case id, position
            case workoutDayId = "workout_day_id"
            case exerciseId = "exercise_id"
            case targetSets = "target_sets"
            case repMin = "rep_min"
            case repMax = "rep_max"
        }
    }
}
