import SwiftUI
import WorkoutCore

/// Logs one planned day slot (day + week of a mesocycle), one exercise at a time.
struct PlannedLogger: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let v: DataView
    let dayId: String
    let week: Int
    @State private var state = LogState()
    @State private var current: String?
    /// Date and gym chosen before the first set, when the session doesn't exist yet.
    @State private var draft: Store.SessionDraft
    @FocusState private var focus: SetField?

    init(v: DataView, dayId: String, week: Int) {
        self.v = v
        self.dayId = dayId
        self.week = week
        let plan = v.plan(of: dayId)
        let session = v.session(day: dayId, week: week)
        // Resume at the first exercise that isn't complete yet.
        let open = plan.first { v.sets(in: session?.id, exercise: $0.exerciseId).count < $0.targetSets }
        _current = State(initialValue: (open ?? plan.first)?.id)
        _draft = State(initialValue: Store.SessionDraft(gymId: v.lastGymId))
    }

    var body: some View {
        let plan = v.plan(of: dayId).filter { v.exercise[$0.exerciseId] != nil }
        if let day = v.day[dayId], let i = plan.firstIndex(where: { $0.id == current }) ?? plan.indices.first,
           let exercise = v.exercise[plan[i].exerciseId] {
            content(day, plan, i, exercise)
        } else {
            ContentUnavailableView("No Exercises", systemImage: "list.bullet", description: Text("Add some to this day under Plan."))
        }
    }

    private func content(_ day: WorkoutDay, _ plan: [DayExercise], _ i: Int, _ exercise: Exercise) -> some View {
        let item = plan[i]
        let session = v.session(day: day.id, week: week)
        let last = v.lastSets(exercise.id, excluding: session?.id)
        return LogScreen(focus: $focus) {
            SessionMeta(
                v: v, startedAt: session == nil ? draft.startedAt : session?.startedAt.flatMap(Timestamp.date),
                gymId: session == nil ? draft.gymId : session?.gymId
            ) { date in
                if let session { model.perform { try $0.setDate(date, ofSession: session.id) } } else { draft.startedAt = Timestamp.moved(.now, toDayOf: date) }
            } onGym: { gymId in
                if let session { model.perform { try $0.setGym(gymId, ofSession: session.id) } } else { draft.gymId = gymId }
            }
            SyncBadge()
            ExerciseBars(bars: plan.map { p in
                let n = v.sets(in: session?.id, exercise: p.exerciseId).count
                return (p.id, v.exercise[p.exerciseId]?.label ?? "", n >= p.targetSets ? .done : n > 0 ? .started : .empty)
            }, current: item.id) { go(to: $0) }
            ExerciseHeader(
                exercise: exercise, detail: "\(exercise.primaryMuscle) · \(item.targetSets) sets · \(item.repMin)–\(item.repMax) reps", last: last)
            SetTable(
                v: v, exercise: exercise, logged: v.sets(in: session?.id, exercise: exercise.id), last: last, baseRows: item.targetSets,
                fallback: SetValue(weightKg: 0, reps: item.repMin), state: $state, focus: $focus
            ) { store, number, kg, reps in
                try store.logSet(day: day, week: week, draft: draft, exerciseId: exercise.id, setNumber: number, weightKg: kg, reps: reps)
            }
        } footer: {
            PreviousButton { go(to: plan[i - 1].id) }.disabled(i == 0)
            if i + 1 < plan.count {
                Button("Next · \(v.exercise[plan[i + 1].exerciseId]?.label ?? "")") { go(to: plan[i + 1].id) }.buttonStyle(PrimaryButtonStyle())
            } else {
                Button("Finish Session") {
                    if let session, !model.perform({ try $0.finishSession(session.id) }) { return }
                    model.rest.stop()
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .navigationTitle("Day \(day.position) · \(day.name)")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Text("\(i + 1)/\(plan.count)").monospacedDigit().foregroundStyle(.secondary).accessibilityLabel("Exercise \(i + 1) of \(plan.count)")
            }
        }
    }

    private func go(to id: String) {
        focus = nil
        current = id
    }
}
