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
    /// The date and gym picked for a workout before its first set.
    public struct SessionDraft: Sendable {
        public var gymId: String?
        public var startedAt: Date?
        public init(gymId: String? = nil, startedAt: Date? = nil) {
            self.gymId = gymId
            self.startedAt = startedAt
        }
    }

    /// Start a workout from a routine and return its id. Call this with the first set, so just
    /// opening a routine doesn't log anything. Copies the exercises and their targets: changing the
    /// routine later leaves the workout as it was.
    @discardableResult
    public func startRoutine(_ routineId: String, draft: SessionDraft = .init()) throws -> String {
        let v = try current()
        let session = Session(routineId: routineId, gymId: draft.gymId, startedAt: Timestamp.string(draft.startedAt ?? now()))
        try enqueue(.upsert, .session(session))
        for (i, entry) in v.entries(ofRoutine: routineId).enumerated() {
            try enqueue(.upsert, .sessionExercise(SessionExercise(
                sessionId: session.id, exerciseId: entry.exerciseId, position: i + 1,
                targetSets: entry.targetSets, repMin: entry.repMin, repMax: entry.repMax)))
        }
        return session.id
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
    /// Start a freestyle workout and return its id.
    @discardableResult
    public func startFreestyle() throws -> String {
        let session = Session(gymId: try current().lastGymId, startedAt: timestamp)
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

// MARK: - Exercises of a workout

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

// MARK: - Routines

extension Store {
    /// Create or rename a routine.
    public func saveRoutine(_ routine: Routine) throws {
        var r = routine
        r.name = r.name.trimmed
        if r.name.isEmpty { throw ActionError("Name is required") }
        let v = try current()
        if let clash = v.data.routines.first(where: { $0.id != r.id && $0.name.lowercased() == r.name.lowercased() }) {
            throw ActionError("“\(clash.name)” already exists" + (clash.archived ? " but is archived. Restore it instead" : ""))
        }
        try enqueue(.upsert, .routine(r))
    }

    /// Create a routine at the end of the list and return its id.
    @discardableResult
    public func addRoutine(named name: String) throws -> String {
        let routine = Routine(name: name, position: (try current().routines.last?.position ?? 0) + 1)
        try saveRoutine(routine)
        return routine.id
    }

    /// Copy a routine with its exercises, as "Upper copy", and return the new one's id.
    @discardableResult
    public func duplicateRoutine(_ routine: Routine) throws -> String {
        let v = try current()
        let taken = Set(v.data.routines.map { $0.name.lowercased() })
        let names = ["\(routine.name) copy"] + (2...taken.count + 2).map { "\(routine.name) copy \($0)" }
        let id = try addRoutine(named: names.first { !taken.contains($0.lowercased()) }!)
        for var item in v.exercises(of: routine.id) {
            item.id = RowID.new()
            item.routineId = id
            try enqueue(.upsert, .routineExercise(item))
        }
        return id
    }

    /// Reorder, with the offsets SwiftUI's onMove gives.
    public func moveRoutines(from source: IndexSet, to destination: Int) throws {
        for (i, var routine) in try current().routines.moving(source, to: destination).enumerated() where routine.position != i + 1 {
            routine.position = i + 1
            try enqueue(.upsert, .routine(routine))
        }
    }

    /// Hide a routine and take it off the schedule, or bring it back. Its workouts are kept.
    public func setArchived(_ archived: Bool, _ routine: Routine) throws {
        let v = try current()
        var r = routine
        r.archived = archived
        if archived {
            let entries = v.data.schedule.filter { $0.routineId == r.id }
            if entries.contains(where: { $0.kind == .rotation }) { try keepRound() }
            for entry in entries { try enqueue(.delete, .scheduleEntry(entry)) }
            try arrange(try current().rotationEntries)
        } else {
            r.position = (v.routines.last?.position ?? 0) + 1
        }
        try enqueue(.upsert, .routine(r))
    }

    private func arrange(_ items: [RoutineExercise]) throws {
        for (i, var item) in items.enumerated() where item.position != i + 1 {
            item.position = i + 1
            try enqueue(.upsert, .routineExercise(item))
        }
    }

    public func addExercise(_ exerciseId: String, toRoutine id: String) throws {
        let position = (try current().exercises(of: id).last?.position ?? 0) + 1
        try enqueue(.upsert, .routineExercise(RoutineExercise(routineId: id, exerciseId: exerciseId, position: position)))
    }

    /// Reorder, with the offsets SwiftUI's onMove gives.
    public func moveExercises(from source: IndexSet, to destination: Int, inRoutine id: String) throws {
        try arrange(try current().exercises(of: id).moving(source, to: destination))
    }

    public func removeFromRoutine(_ item: RoutineExercise) throws {
        try enqueue(.delete, .routineExercise(item))
        try arrange(try current().exercises(of: item.routineId))
    }

    /// Change the targets. The position stays: it can have moved since the item was read.
    public func updateTargets(_ item: RoutineExercise) throws {
        guard var saved = try current().exercises(of: item.routineId).first(where: { $0.id == item.id }) else { return }
        saved.targetSets = item.targetSets
        saved.repMin = item.repMin
        saved.repMax = max(item.repMin, item.repMax)
        try enqueue(.upsert, .routineExercise(saved))
    }
}

// MARK: - Schedule

extension Store {
    private func updateSettings(_ change: (inout Settings) -> Void) throws {
        var s = try current().data.settings ?? Settings()
        change(&s)
        try enqueue(.upsert, .settings(s))
    }

    /// Both ways of scheduling keep their own setup.
    public func setScheduleMode(_ mode: ScheduleMode) throws { try updateSettings { $0.scheduleMode = mode } }

    /// Give a weekday (1 = Monday) a routine, or make it a rest day.
    public func setRoutine(_ routineId: String?, onWeekday weekday: Int) throws {
        // All entries: two devices can have filled the same day.
        var entries = try current().data.schedule.filter { $0.kind == .week && $0.position == weekday }.sorted { $0.id < $1.id }
        if let routineId {
            var entry = entries.isEmpty ? ScheduleEntry(kind: .week, position: weekday, routineId: nil) : entries.removeFirst()
            entry.routineId = routineId
            try enqueue(.upsert, .scheduleEntry(entry))
        }
        for entry in entries { try enqueue(.delete, .scheduleEntry(entry)) }
    }

    /// Editing the loop must not bring back workouts of earlier rounds, so what counts from now on
    /// starts with the round in progress. Call before each edit.
    private func keepRound() throws {
        let v = try current()
        let start = v.rotation.roundStart ?? now()
        if let since = v.rotationSince, abs(since.timeIntervalSince(start)) < 1 { return }
        try updateSettings {
            $0.scheduleMode = $0.scheduleMode ?? .week
            $0.rotationSince = Timestamp.string(start)
        }
    }

    private func arrange(_ entries: [ScheduleEntry]) throws {
        for (i, var entry) in entries.enumerated() where entry.position != i + 1 {
            entry.position = i + 1
            try enqueue(.upsert, .scheduleEntry(entry))
        }
    }

    /// Add a routine to the end of the loop, or a rest day (nil).
    public func addToRotation(_ routineId: String?) throws {
        try keepRound()
        let position = (try current().rotationEntries.last?.position ?? 0) + 1
        try enqueue(.upsert, .scheduleEntry(ScheduleEntry(kind: .rotation, position: position, routineId: routineId)))
    }

    /// Reorder, with the offsets SwiftUI's onMove gives.
    public func moveRotation(from source: IndexSet, to destination: Int) throws {
        try keepRound()
        try arrange(try current().rotationEntries.moving(source, to: destination))
    }

    public func removeFromRotation(_ entry: ScheduleEntry) throws {
        try keepRound()
        try enqueue(.delete, .scheduleEntry(entry))
        try arrange(try current().rotationEntries)
    }

    public func setWorkoutsPerWeek(_ count: Int) throws {
        try updateSettings {
            $0.scheduleMode = $0.scheduleMode ?? .week
            $0.rotationPerWeek = min(14, max(1, count))
        }
    }

    /// Start the loop over from its first workout.
    public func restartRotation() throws {
        try updateSettings {
            $0.scheduleMode = $0.scheduleMode ?? .week
            $0.rotationSince = timestamp
        }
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
        try updateSettings { $0.restSeconds = min(1800, max(0, seconds)) }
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
