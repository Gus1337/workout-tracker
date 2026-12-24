import SwiftUI
import WorkoutCore

/// Logs one workout, one exercise at a time. One from a routine is created with its first set, so
/// just opening it doesn't log anything; a freestyle one exists already and gets exercises as you go.
struct WorkoutLogger: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let v: DataView
    let routineId: String?
    @State private var sessionId: String?
    @State private var state = LogState()
    @State private var current: String?
    /// Date and gym chosen before the first set, when the session doesn't exist yet.
    @State private var draft: Store.SessionDraft
    @State private var picking = false
    @State private var editing = false
    @State private var confirmEmpty = false
    @State private var discardAfterEditing = false
    @FocusState private var focus: SetField?

    /// A new workout from a routine, or the one in progress.
    init(v: DataView, routineId: String) {
        self.init(v: v, routineId: routineId, sessionId: v.openWorkout(ofRoutine: routineId, at: .now)?.id)
    }

    init(v: DataView, sessionId: String) {
        self.init(v: v, routineId: v.session[sessionId]?.routineId, sessionId: sessionId)
    }

    private init(v: DataView, routineId: String?, sessionId: String?) {
        self.v = v
        self.routineId = routineId
        let entries = Self.entries(v, routineId, sessionId)
        // Resume at the first exercise that isn't complete yet, or the latest one without targets.
        let open = entries.first { v.sets(in: sessionId, exercise: $0.exerciseId).count < $0.targetSets ?? 0 }
        _sessionId = State(initialValue: sessionId)
        _current = State(initialValue: (open ?? (routineId == nil ? entries.last : entries.first))?.exerciseId)
        _draft = State(initialValue: Store.SessionDraft(gymId: v.lastGymId))
    }

    private static func entries(_ v: DataView, _ routineId: String?, _ sessionId: String?) -> [WorkoutEntry] {
        (sessionId.map(v.entries(of:)) ?? routineId.map(v.entries(ofRoutine:)) ?? []).filter { v.exercise[$0.exerciseId] != nil }
    }

    var body: some View {
        if let sessionId, v.session[sessionId] == nil {
            ContentUnavailableView("Workout Not Found", systemImage: "questionmark.circle")
        } else {
            content(sessionId.flatMap { v.session[$0] })
        }
    }

    private func content(_ session: Session?) -> some View {
        let entries = Self.entries(v, routineId, sessionId)
        let i = entries.firstIndex { $0.exerciseId == current } ?? (routineId == nil ? entries.indices.last : entries.indices.first)
        return LogScreen(focus: $focus) {
            SessionMeta(
                v: v, startedAt: session == nil ? draft.startedAt : session.flatMap { v.date[$0.id] },
                gymId: session == nil ? draft.gymId : session?.gymId
            ) { date in
                if let session { model.perform { try $0.setDate(date, ofSession: session.id) } } else { draft.startedAt = Timestamp.moved(.now, toDayOf: date) }
            } onGym: { gymId in
                if let session { model.perform { try $0.setGym(gymId, ofSession: session.id) } } else { draft.gymId = gymId }
            }
            SyncBadge()
            if let i, let exercise = v.exercise[entries[i].exerciseId] {
                HStack(spacing: 10) {
                    ExerciseBars(bars: entries.map(bar), current: exercise.id, onPick: go)
                    if session != nil {
                        Button("Add exercise", systemImage: "plus.circle.fill") { picking = true }
                        Button("Edit exercises", systemImage: "list.bullet.circle.fill") { editing = true }
                    }
                }
                .labelStyle(.iconOnly).font(.title2)
                log(entries[i], exercise)
            } else if session == nil {
                ContentUnavailableView("No Exercises", systemImage: "list.bullet", description: Text("Add some to this routine under Plan.")).padding(.top, 40)
            } else {
                ContentUnavailableView("No Exercises Yet", systemImage: "dumbbell", description: Text("Add the first one to start logging.")).padding(.top, 40)
            }
        } footer: {
            if let i, entries.count > 1 { PreviousButton { go(to: entries[i - 1].exerciseId) }.disabled(i == 0) }
            if let i, i + 1 < entries.count {
                Button("Next · \(v.exercise[entries[i + 1].exerciseId]?.label ?? "")") { go(to: entries[i + 1].exerciseId) }.buttonStyle(PrimaryButtonStyle())
            } else if routineId == nil {
                Button("Add Exercise", systemImage: "plus") { picking = true }.buttonStyle(PrimaryButtonStyle())
            } else {
                Button(session?.finishedAt == nil ? "Finish Workout" : "Done", action: finish).buttonStyle(PrimaryButtonStyle())
            }
        }
        .navigationTitle(session.map(v.name(of:)) ?? routineId.flatMap { v.routine[$0]?.name } ?? "Workout")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if routineId == nil {
                    Button(session?.finishedAt == nil ? "Finish" : "Done", action: finish)
                } else if let i {
                    Text("\(i + 1)/\(entries.count)").monospacedDigit().foregroundStyle(.secondary).accessibilityLabel("Exercise \(i + 1) of \(entries.count)")
                }
            }
        }
        .task { if entries.isEmpty, session != nil { picking = true } }
        .sheet(isPresented: $picking) {
            ExercisePicker(gymId: session?.gymId, used: Set(entries.map(\.exerciseId))) { id in
                if let session, model.perform({ try $0.addExercise(id, toSession: session.id) }) { go(to: id) }
            }
        }
        .sheet(isPresented: $editing, onDismiss: { if discardAfterEditing { discard() } }) {
            if let session {
                SessionExerciseList(sessionId: session.id) {
                    discardAfterEditing = true
                    editing = false
                }
            }
        }
        .confirmationDialog("Nothing logged. Discard this workout?", isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button("Discard Workout", role: .destructive, action: discard)
        }
    }

    @ViewBuilder private func log(_ entry: WorkoutEntry, _ exercise: Exercise) -> some View {
        let last = v.lastSets(exercise.id, excluding: sessionId)
        ExerciseHeader(exercise: exercise, detail: detail(entry, exercise), last: last)
        SetTable(
            v: v, exercise: exercise, logged: v.sets(in: sessionId, exercise: exercise.id), last: last,
            baseRows: entry.targetSets ?? max(1, last.count),
            fallback: entry.targetSets == nil ? SetValue() : SetValue(weightKg: 0, reps: entry.repMin),
            state: $state, focus: $focus
        ) { store, number, kg, reps in
            guard let id = try sessionId ?? routineId.map({ try store.startRoutine($0, draft: draft) }) else { return }
            sessionId = id
            try store.logSet(sessionId: id, exerciseId: exercise.id, setNumber: number, weightKg: kg, reps: reps)
        }
    }

    private func detail(_ entry: WorkoutEntry, _ exercise: Exercise) -> String {
        guard let sets = entry.targetSets, let low = entry.repMin, let high = entry.repMax else {
            return [exercise.primaryMuscle, v.homeGym(of: exercise)?.name].compactMap(\.self).joined(separator: " · ")
        }
        return "\(exercise.primaryMuscle) · \(sets.counted("set")) · \(low)–\(high) reps"
    }

    private func bar(_ entry: WorkoutEntry) -> (id: String, name: String, fill: ExerciseBars.Fill) {
        let n = v.sets(in: sessionId, exercise: entry.exerciseId).count
        return (entry.exerciseId, v.exercise[entry.exerciseId]?.label ?? "", n == 0 ? .empty : n >= entry.targetSets ?? 1 ? .done : .started)
    }

    private func go(to id: String) {
        focus = nil
        current = id
    }

    private func finish() {
        if let sessionId {
            guard !v.sets(in: sessionId).isEmpty else {
                confirmEmpty = true
                return
            }
            guard model.perform({ try $0.finishSession(sessionId) }) else { return }
        }
        model.rest.stop()
        dismiss()
    }

    private func discard() {
        model.rest.stop()
        dismiss()
        if let sessionId { model.perform { try $0.discardSession(sessionId) } }
    }
}

/// Reorder and remove the exercises of a workout, or discard it.
private struct SessionExerciseList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let sessionId: String
    let onDiscard: () -> Void
    @State private var removing: Exercise?
    @State private var confirmDiscard = false

    var body: some View {
        WithData { v in
            let total = v.sets(in: sessionId).count
            NavigationStack {
                List {
                    Section {
                        ForEach(v.entries(of: sessionId), id: \.exerciseId) { entry in
                            LabeledContent(v.exercise[entry.exerciseId]?.label ?? "?") {
                                Text("^[\(v.sets(in: sessionId, exercise: entry.exerciseId).count) set](inflect: true)")
                            }
                        }
                        .onMove { from, to in model.perform { try $0.moveExercises(from: from, to: to, inSession: sessionId) } }
                        .onDelete { offsets in
                            let entries = v.entries(of: sessionId)
                            guard let i = offsets.first, entries.indices.contains(i) else { return }
                            let id = entries[i].exerciseId
                            if v.sets(in: sessionId, exercise: id).isEmpty { remove(id) } else { removing = v.exercise[id] }
                        }
                    }
                    Section {
                        Button("Discard Workout", role: .destructive) { confirmDiscard = true }
                            .confirmationDialog(
                                total > 0 ? "Discard this workout and its ^[\(total) logged set](inflect: true)?" : "Discard this workout?",
                                isPresented: $confirmDiscard, titleVisibility: .visible
                            ) { Button("Discard Workout", role: .destructive, action: onDiscard) }
                    }
                }
                .environment(\.editMode, .constant(.active))
                .navigationTitle("Exercises")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .alert(
                    "Remove \(removing?.label ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
                ) { exercise in
                    Button("Remove", role: .destructive) { remove(exercise.id) }
                    Button("Cancel", role: .cancel) {}
                } message: { _ in Text("Its logged sets in this workout are deleted too.") }
            }
        }
    }

    private func remove(_ id: String) { model.perform { try $0.removeExercise(id, fromSession: sessionId) } }
}
