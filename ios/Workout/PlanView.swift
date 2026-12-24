import SwiftUI
import WorkoutCore

struct PlanView: View {
    var body: some View {
        NavigationStack {
            WithData { v in
                if let meso = v.activeMesocycle {
                    MesocyclePlan(v: v, meso: meso)
                } else {
                    ContentUnavailableView("No Active Mesocycle", systemImage: "calendar")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Plan")
            .routes()
        }
    }
}

private struct MesocyclePlan: View {
    @Environment(AppModel.self) private var model
    let v: DataView
    let meso: Mesocycle
    @State private var confirmNext = false

    var body: some View {
        let days = v.days(of: meso.id)
        let weeks = Array(1...max(1, meso.weeks))
        let done = weeks.reduce(0) { n, week in n + days.filter { v.isDone(v.session(day: $0.id, week: week)) }.count }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Mesocycle \(meso.number) · \(done) of \(days.count * meso.weeks) sessions").foregroundStyle(.secondary)
                // Tap a cell to log or edit it.
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Color.clear.frame(width: 30, height: 1)
                        ForEach(days) { Text($0.name).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7) }
                    }
                    ForEach(weeks, id: \.self) { week in
                        GridRow {
                            Text("W\(week)").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                            ForEach(days) { cell($0, week) }
                        }
                    }
                }
                Text("Number = sets logged. Dashed = skipped.").font(.footnote).foregroundStyle(.secondary)
                VStack(spacing: 0) {
                    ForEach(days) { day in
                        NavigationLink(value: Route.day(id: day.id)) {
                            HStack {
                                Text("Day \(day.position) · \(day.name)")
                                Spacer()
                                Text("^[\(v.plan(of: day.id).count) exercise](inflect: true)").foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 20).frame(minHeight: 54).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        if day.id != days.last?.id { Divider().padding(.leading, 20) }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
                Button("Start Mesocycle \(meso.number + 1) From This Plan") { confirmNext = true }
                    .buttonStyle(SecondaryButtonStyle())
                    .confirmationDialog(
                        "Start Mesocycle \(meso.number + 1) with this plan? Mesocycle \(meso.number) will be marked done.",
                        isPresented: $confirmNext, titleVisibility: .visible
                    ) { Button("Start Mesocycle \(meso.number + 1)") { model.perform { try $0.startNextMesocycle(from: meso) } } }
            }
            .padding(.horizontal).padding(.bottom)
        }
    }

    private func cell(_ day: WorkoutDay, _ week: Int) -> some View {
        let state = v.state(of: day, week: week, in: meso)
        let sets = v.sets(in: v.session(day: day.id, week: week)?.id).count
        let shape = RoundedRectangle(cornerRadius: 14)
        return NavigationLink(value: Route.slot(dayId: day.id, week: week)) {
            Text(state == .done ? "\(sets)" : state == .next ? "Next" : "")
                .font(state == .next ? .subheadline.bold() : .title3.monospacedDigit())
                .foregroundStyle(state == .next ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(state == .done ? Color(.secondarySystemGroupedBackground) : .clear, in: shape)
                .overlay {
                    switch state {
                    case .done: EmptyView()
                    case .next: shape.strokeBorder(.tint, lineWidth: 2)
                    case .skipped: shape.strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [4]))
                    case .upcoming: shape.strokeBorder(.quaternary)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Week \(week), day \(day.position) \(day.name)")
        .accessibilityValue(state == .done ? "done, \(sets) sets" : String(describing: state))
    }
}

/// The exercises of one day. Changes apply to the whole mesocycle.
struct DayEditor: View {
    @Environment(AppModel.self) private var model
    let v: DataView
    let dayId: String
    @State private var editing: DayExercise?
    @State private var removing: DayExercise?
    @State private var adding = false

    var body: some View {
        let plan = v.plan(of: dayId)
        let day = v.day[dayId]
        List {
            Section {
                ForEach(plan) { item in
                    Button { editing = item } label: {
                        VStack(alignment: .leading) {
                            Text(name(item)).foregroundStyle(Color.primary)
                            Text("\(item.targetSets) sets · \(item.repMin)–\(item.repMax) reps · \(v.exercise[item.exerciseId]?.primaryMuscle ?? "")")
                                .font(.footnote).foregroundStyle(Color.secondary)
                        }
                    }
                }
                .onMove { from, to in model.perform { try $0.movePlan(from: from, to: to, inDay: dayId) } }
                .onDelete { offsets in removing = offsets.first.map { plan[$0] } }
                Button("Add Exercise", systemImage: "plus") { adding = true }
            } footer: {
                Text("Tap Edit to reorder. Swipe left to remove.")
            }
        }
        .navigationTitle(day.map { "Day \($0.position) · \($0.name)" } ?? "Day")
        .toolbar { EditButton() }
        .sheet(item: $editing) { PlanItemForm(item: $0) }
        .sheet(isPresented: $adding) {
            ExercisePicker(gymId: v.lastGymId, used: Set(plan.map(\.exerciseId))) { id in model.perform { try $0.addExercise(id, toDay: dayId) } }
        }
        .alert(
            "Remove \(removing.map(name) ?? "") from this day?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
        ) { item in
            Button("Remove", role: .destructive) { model.perform { try $0.removeFromPlan(item) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Sets you already logged are kept.") }
    }

    private func name(_ item: DayExercise) -> String { v.exercise[item.exerciseId]?.label ?? "?" }
}

/// Target sets and reps of one planned exercise.
private struct PlanItemForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var item: DayExercise
    @State private var problem: String?

    var body: some View {
        WithData { v in
            NavigationStack {
                Form {
                    Section {
                        Stepper(value: $item.targetSets, in: 1...10) { LabeledContent("Sets", value: "\(item.targetSets)") }
                        Stepper(value: $item.repMin, in: 1...100) { LabeledContent("Min reps", value: "\(item.repMin)") }
                            .onChange(of: item.repMin) { item.repMax = max(item.repMin, item.repMax) }
                        Stepper(value: $item.repMax, in: item.repMin...100) { LabeledContent("Max reps", value: "\(item.repMax)") }
                    }
                    if let exercise = v.exercise[item.exerciseId] {
                        Section {
                            NavigationLink("Edit Exercise") { ExerciseForm(exercise: exercise) }
                        } footer: { Text("Name, muscles, weight step and rest time.") }
                    }
                }
                .navigationTitle(v.exercise[item.exerciseId]?.label ?? "Exercise")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
                }
                .problemAlert($problem)
            }
        }
    }

    private func save() {
        do {
            // Keep the position from the latest data: it can have moved since the form opened.
            if let current = model.store.view?.plan(of: item.workoutDayId).first(where: { $0.id == item.id }) {
                item.position = current.position
                if item != current { try model.store.updatePlan(item) }
            }
            model.syncNow()
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
