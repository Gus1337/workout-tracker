import SwiftUI
import WorkoutCore

/// A workout with no plan: exercises are added as you go, each logged like a planned one.
struct FreestyleLogger: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let v: DataView
    let sessionId: String
    @State private var state = LogState()
    @State private var current: String?
    @State private var picking = false
    @State private var editing = false
    @State private var confirmEmpty = false
    @State private var discardAfterEditing = false
    @FocusState private var focus: SetField?

    init(v: DataView, sessionId: String) {
        self.v = v
        self.sessionId = sessionId
        _current = State(initialValue: v.entries(of: sessionId).last?.exerciseId) // resume at the latest exercise
    }

    var body: some View {
        if let session = v.session[sessionId] {
            content(session)
        } else {
            ContentUnavailableView("Workout Not Found", systemImage: "questionmark.circle")
        }
    }

    private func content(_ session: Session) -> some View {
        let exercises = v.entries(of: sessionId).compactMap { v.exercise[$0.exerciseId] }
        let i = exercises.firstIndex { $0.id == current } ?? exercises.indices.last
        return LogScreen(focus: $focus) {
            SessionMeta(v: v, startedAt: session.startedAt.flatMap(Timestamp.date), gymId: session.gymId) { date in
                model.perform { try $0.setDate(date, ofSession: sessionId) }
            } onGym: { gymId in
                model.perform { try $0.setGym(gymId, ofSession: sessionId) }
            }
            SyncBadge()
            if let i {
                let exercise = exercises[i]
                let last = v.lastSets(exercise.id, excluding: sessionId)
                HStack(spacing: 10) {
                    ExerciseBars(bars: exercises.map { ($0.id, $0.label, v.sets(in: sessionId, exercise: $0.id).isEmpty ? .empty : .done) }, current: exercise.id, onPick: go)
                    Button("Add exercise", systemImage: "plus.circle.fill") { picking = true }
                    Button("Edit exercises", systemImage: "list.bullet.circle.fill") { editing = true }
                }
                .labelStyle(.iconOnly).font(.title2)
                ExerciseHeader(
                    exercise: exercise, detail: [exercise.primaryMuscle, v.homeGym(of: exercise)?.name].compactMap(\.self).joined(separator: " · "), last: last)
                SetTable(
                    v: v, exercise: exercise, logged: v.sets(in: sessionId, exercise: exercise.id), last: last, baseRows: max(1, last.count),
                    state: $state, focus: $focus
                ) { store, number, kg, reps in
                    try store.logSet(sessionId: sessionId, exerciseId: exercise.id, setNumber: number, weightKg: kg, reps: reps)
                }
            } else {
                ContentUnavailableView("No Exercises Yet", systemImage: "dumbbell", description: Text("Add the first one to start logging.")).padding(.top, 40)
            }
        } footer: {
            if let i, exercises.count > 1 { PreviousButton { go(to: exercises[i - 1].id) }.disabled(i == 0) }
            if let i, i + 1 < exercises.count {
                Button("Next · \(exercises[i + 1].label)") { go(to: exercises[i + 1].id) }.buttonStyle(PrimaryButtonStyle())
            } else {
                Button("Add Exercise", systemImage: "plus") { picking = true }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .navigationTitle(session.week.map { "Freestyle · Week \($0)" } ?? "Freestyle")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(session.finishedAt == nil ? "Finish" : "Done", action: finish)
            }
        }
        .task { if exercises.isEmpty { picking = true } }
        .sheet(isPresented: $picking) {
            ExercisePicker(gymId: session.gymId, used: Set(exercises.map(\.id))) { id in
                if model.perform({ try $0.addExercise(id, toSession: sessionId) }) { go(to: id) }
            }
        }
        .sheet(isPresented: $editing, onDismiss: { if discardAfterEditing { discard() } }) {
            SessionExerciseList(sessionId: sessionId) {
                discardAfterEditing = true
                editing = false
            }
        }
        .confirmationDialog("Nothing logged. Discard this workout?", isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button("Discard Workout", role: .destructive, action: discard)
        }
    }

    private func go(to id: String) {
        focus = nil
        current = id
    }

    private func finish() {
        guard !v.sets(in: sessionId).isEmpty else {
            confirmEmpty = true
            return
        }
        guard model.perform({ try $0.finishSession(sessionId) }) else { return }
        model.rest.stop()
        dismiss()
    }

    private func discard() {
        model.rest.stop()
        dismiss()
        model.perform { try $0.discardSession(sessionId) }
    }
}

/// Reorder and remove the exercises of a freestyle workout, or discard it.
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
