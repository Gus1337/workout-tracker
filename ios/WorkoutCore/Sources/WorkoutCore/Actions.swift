import Foundation

// Every edit the app can make. All go through the outbox, so they work offline.
// Parents are queued before children, and children are deleted explicitly before their parent: a
// child write left queued behind its parent's delete would be refused and stay stuck.

extension Store {
    private func current() throws -> DataView {
        guard let view else { throw ActionError("No data on this phone yet") }
        return view
    }

    private var timestamp: String { Timestamp.string(now()) }
}

// MARK: - Logging

extension Store {
    /// The date and gym picked for a planned day before its first set.
    public struct SessionDraft: Sendable {
        public var gymId: String?
        public var startedAt: Date?
        public init(gymId: String? = nil, startedAt: Date? = nil) {
            self.gymId = gymId
            self.startedAt = startedAt
        }
    }

    /// Log a set of a planned day. The session is created with its first set, so just opening a
    /// day doesn't log it.
    public func logSet(day: WorkoutDay, week: Int, draft: SessionDraft, exerciseId: String, setNumber: Int, weightKg: Double, reps: Int) throws {
        let sessionId: String
        if let existing = try current().session(day: day.id, week: week) {
            sessionId = existing.id
        } else {
            sessionId = RowID.plannedSession(dayId: day.id, week: week)
            try enqueue(.upsert, .session(Session(
                id: sessionId, mesocycleId: day.mesocycleId, workoutDayId: day.id, week: week,
                gymId: draft.gymId, startedAt: Timestamp.string(draft.startedAt ?? now()))))
        }
        try logSet(sessionId: sessionId, exerciseId: exerciseId, setNumber: setNumber, weightKg: weightKg, reps: reps)
    }

    /// Log a set, or correct the one already logged under that number.
    public func logSet(sessionId: String, exerciseId: String, setNumber: Int, weightKg: Double, reps: Int) throws {
        let existing = try current().sets(in: sessionId, exercise: exerciseId).first { $0.setNumber == setNumber }
        try enqueue(.upsert, .setLog(SetLog(
            id: existing?.id ?? RowID.set(sessionId: sessionId, exerciseId: exerciseId, setNumber: setNumber),
            sessionId: sessionId, exerciseId: exerciseId, setNumber: setNumber, weightKg: weightKg, reps: reps, loggedAt: timestamp)))
    }

    public func deleteSet(_ set: SetLog) throws { try enqueue(.delete, .setLog(set)) }
}

// MARK: - Sessions

extension Store {
    /// Start a freestyle workout and return its id. It counts toward the active mesocycle's
    /// current week when there is one.
    @discardableResult
    public func startFreestyle() throws -> String {
        let v = try current()
        let meso = v.activeMesocycle
        let session = Session(mesocycleId: meso?.id, week: meso.map(v.currentWeek), gymId: v.lastGymId, startedAt: timestamp)
        try enqueue(.upsert, .session(session))
        return session.id
    }

    private func updateSession(_ id: String, _ change: (inout Session) -> Void) throws {
        guard var s = try current().session[id] else { return }
        change(&s)
        try enqueue(.upsert, .session(s))
    }

    public func setGym(_ gymId: String?, ofSession id: String) throws { try updateSession(id) { $0.gymId = gymId } }

    /// Move a session to another day, keeping its time of day.
    public func setDate(_ day: Date, ofSession id: String) throws {
        try updateSession(id) { s in
            let start = s.startedAt.flatMap(Timestamp.date) ?? now()
            s.startedAt = Timestamp.string(Timestamp.moved(start, toDayOf: day))
        }
    }

    /// Editing a finished workout later keeps its original finish time.
    public func finishSession(_ id: String) throws {
        guard let s = try current().session[id], s.finishedAt == nil else { return }
        try updateSession(id) { $0.finishedAt = timestamp }
    }

    /// Delete a session with all its sets and exercises.
    public func discardSession(_ id: String) throws {
        let v = try current()
        for set in v.sets(in: id) { try enqueue(.delete, .setLog(set)) }
        for row in v.data.sessionExercises where row.sessionId == id { try enqueue(.delete, .sessionExercise(row)) }
        if let s = v.session[id] { try enqueue(.delete, .session(s)) }
    }
}

// MARK: - Exercises of a freestyle session

extension Store {
    /// Rewrite positions 1..n in the given order, creating rows for exercises that only have sets.
    private func arrange(_ exerciseIds: [String], in sessionId: String) throws {
        let rows = Dictionary(uniqueKeysWithValues: try current().entries(of: sessionId).map { ($0.exerciseId, $0.row) })
        for (i, exerciseId) in exerciseIds.enumerated() {
            var row = (rows[exerciseId] ?? nil) ?? SessionExercise(sessionId: sessionId, exerciseId: exerciseId, position: 0)
            guard row.position != i + 1 else { continue }
            row.position = i + 1
            try enqueue(.upsert, .sessionExercise(row))
        }
    }

    public func addExercise(_ exerciseId: String, toSession id: String) throws {
        let ids = try current().entries(of: id).map(\.exerciseId)
        if !ids.contains(exerciseId) { try arrange(ids + [exerciseId], in: id) }
    }

    /// Reorder, with the offsets SwiftUI's onMove gives.
    public func moveExercises(from source: IndexSet, to destination: Int, inSession id: String) throws {
        try arrange(try current().entries(of: id).map(\.exerciseId).moving(source, to: destination), in: id)
    }

    /// Remove an exercise from a session, with its logged sets.
    public func removeExercise(_ exerciseId: String, fromSession id: String) throws {
        let v = try current()
        for set in v.sets(in: id, exercise: exerciseId) { try enqueue(.delete, .setLog(set)) }
        // All rows: duplicates from two devices are hidden but would otherwise reappear.
        for row in v.data.sessionExercises where row.sessionId == id && row.exerciseId == exerciseId {
            try enqueue(.delete, .sessionExercise(row))
        }
        try arrange(try current().entries(of: id).map(\.exerciseId), in: id)
    }
}

// MARK: - Plan

extension Store {
    private func arrange(_ items: [DayExercise]) throws {
        for (i, item) in items.enumerated() where item.position != i + 1 {
            var item = item
            item.position = i + 1
            try enqueue(.upsert, .dayExercise(item))
        }
    }

    public func addExercise(_ exerciseId: String, toDay dayId: String) throws {
        let position = try current().plan(of: dayId).count + 1
        try enqueue(.upsert, .dayExercise(DayExercise(workoutDayId: dayId, exerciseId: exerciseId, position: position)))
    }

    /// Reorder, with the offsets SwiftUI's onMove gives.
    public func movePlan(from source: IndexSet, to destination: Int, inDay dayId: String) throws {
        try arrange(try current().plan(of: dayId).moving(source, to: destination))
    }

    public func removeFromPlan(_ item: DayExercise) throws {
        try enqueue(.delete, .dayExercise(item))
        try arrange(try current().plan(of: item.workoutDayId))
    }

    public func updatePlan(_ item: DayExercise) throws {
        var item = item
        item.repMax = max(item.repMin, item.repMax)
        try enqueue(.upsert, .dayExercise(item))
    }

    /// Start the next mesocycle from this one's plan: same days and exercises, no logs.
    /// The old one is marked done first, because the DB allows only one active mesocycle.
    @discardableResult
    public func startNextMesocycle(from old: Mesocycle) throws -> Mesocycle {
        let v = try current()
        if v.data.mesocycles.contains(where: { $0.number == old.number + 1 }) {
            throw ActionError("Mesocycle \(old.number + 1) already exists")
        }
        var finished = old
        finished.status = .done
        let next = Mesocycle(number: old.number + 1, weeks: old.weeks, startedAt: Timestamp.day(now()), status: .active)
        try enqueue(.upsert, .mesocycle(finished))
        try enqueue(.upsert, .mesocycle(next))
        for day in v.days(of: old.id) {
            let newDay = WorkoutDay(mesocycleId: next.id, position: day.position, name: day.name)
            try enqueue(.upsert, .workoutDay(newDay))
            for var item in v.plan(of: day.id) {
                item.id = RowID.new()
                item.workoutDayId = newDay.id
                try enqueue(.upsert, .dayExercise(item))
            }
        }
        return next
    }
}

// MARK: - Library, gyms and settings

extension Store {
    /// Create or update a library exercise. Name + variant must be unique (the DB enforces it too).
    public func saveExercise(_ exercise: Exercise) throws {
        var e = exercise
        e.name = e.name.trimmed
        e.variant = e.variant.trimmed
        if e.name.isEmpty { throw ActionError("Name is required") }
        let clash = try current().data.exercises.first {
            $0.id != e.id && $0.name.lowercased() == e.name.lowercased() && $0.variant.lowercased() == e.variant.lowercased()
        }
        if let clash {
            if clash.archived { throw ActionError("“\(clash.label)” already exists but is archived. Restore it from the exercise library") }
            throw ActionError("“\(clash.label)” already exists" + (e.variant.isEmpty ? ". Add a variant to tell them apart" : ""))
        }
        try enqueue(.upsert, .exercise(e))
    }

    /// Make a catalogue entry one of your exercises and return its id. Reuses (or restores) your own
    /// version if you have one, keeping its name and muscles.
    @discardableResult
    public func addFromCatalogue(_ entry: CatalogueEntry) throws -> String {
        let exercises = try current().data.exercises
        let linked = exercises.filter { $0.catalogueId == entry.id }
        let sameName = exercises.first { $0.catalogueId == nil && $0.variant.isEmpty && $0.name.lowercased() == entry.name.lowercased() }
        guard var mine = linked.first(where: { !$0.archived }) ?? linked.first ?? sameName else {
            let new = Exercise(entry)
            try saveExercise(new)
            return new.id
        }
        if mine.archived || mine.catalogueId == nil {
            mine.archived = false
            mine.catalogueId = entry.id
            try enqueue(.upsert, .exercise(mine))
        }
        return mine.id
    }

    /// Hide an exercise from the library and pickers, or bring it back. History is kept.
    public func setArchived(_ archived: Bool, _ exercise: Exercise) throws {
        var e = exercise
        e.archived = archived
        try enqueue(.upsert, .exercise(e))
    }

    public func saveGym(_ gym: Gym) throws {
        var g = gym
        g.name = g.name.trimmed
        if g.name.isEmpty { throw ActionError("Name is required") }
        if let clash = try current().data.gyms.first(where: { $0.id != g.id && $0.name.lowercased() == g.name.lowercased() }) {
            throw ActionError("“\(clash.name)” already exists")
        }
        try enqueue(.upsert, .gym(g))
    }

    /// Workouts and exercises at the gym are cleared first (the DB would do it too), so a later
    /// edit of one of them can't resend the deleted gym's id.
    public func deleteGym(_ gym: Gym) throws {
        let v = try current()
        for var s in v.data.sessions where s.gymId == gym.id {
            s.gymId = nil
            try enqueue(.upsert, .session(s))
        }
        for var e in v.data.exercises where e.gymId == gym.id {
            e.gymId = nil
            try enqueue(.upsert, .exercise(e))
        }
        try enqueue(.delete, .gym(gym))
    }

    public func setDefaultRest(_ seconds: Int) throws {
        try enqueue(.upsert, .settings(Settings(restSeconds: min(1800, max(0, seconds)))))
    }
}

extension String {
    fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Array {
    /// Same result as SwiftUI's move(fromOffsets:toOffset:), without importing SwiftUI.
    func moving(_ source: IndexSet, to destination: Int) -> [Element] {
        let moved = source.map { self[$0] }
        var rest = indices.filter { !source.contains($0) }.map { self[$0] }
        rest.insert(contentsOf: moved, at: destination - source.count(in: 0..<destination))
        return rest
    }
}
