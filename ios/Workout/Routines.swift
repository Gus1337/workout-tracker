import SwiftUI
import WorkoutCore

/// Rows of the Routines page.
struct RoutineList: View {
    @Environment(AppModel.self) private var model
    let v: DataView
    let open: (String) -> Void
    @State private var naming = false

    var body: some View {
        let archived = v.archivedRoutines
        Section {
            ForEach(v.routines) { routine in
                NavigationLink(value: Route.routine(id: routine.id)) {
                    VStack(alignment: .leading) {
                        Text(routine.name)
                        Text(detail(routine)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    Button("Archive") { model.perform { try $0.setArchived(true, routine) } }.tint(.red)
                    Button("Duplicate") { duplicate(routine) }.tint(.gray)
                }
            }
            .onMove { from, to in model.perform { try $0.moveRoutines(from: from, to: to) } }
            Button("New Routine", systemImage: "plus") { naming = true }
                .nameAlert("New Routine", isPresented: $naming, name: "") { name in
                    open(try model.store.addRoutine(named: name))
                }
        } footer: {
            Text(v.routines.isEmpty ? "A routine is a workout you put together: its exercises, sets and reps." : "Tap to edit, swipe left to duplicate or archive.")
        }
        if !archived.isEmpty {
            Section("Archived") {
                ForEach(archived) { routine in
                    HStack {
                        Text(routine.name).foregroundStyle(.secondary)
                        Spacer()
                        Button("Restore") { model.perform { try $0.setArchived(false, routine) } }
                    }
                }
            }
        }
    }

    private func duplicate(_ routine: Routine) {
        var id: String?
        if model.perform({ id = try $0.duplicateRoutine(routine) }), let id { open(id) }
    }

    /// "5 exercises · Mon, Thu"
    private func detail(_ routine: Routine) -> String {
        let when: String? = switch v.scheduleMode {
        case .week:
            v.weekPlan.filter { $0.value.id == routine.id }.keys.sorted().map { Weekday.short($0) }.joined(separator: ", ")
        case .rotation:
            v.scheduledRoutines.contains { $0.id == routine.id } ? "in rotation" : nil
        }
        return [v.exercises(of: routine.id).count.counted("exercise"), when].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }
}

/// Weekday names, 1 = Monday.
enum Weekday {
    static func full(_ n: Int) -> String { Calendar.current.standaloneWeekdaySymbols[n % 7] }
    static func short(_ n: Int) -> String { Calendar.current.shortStandaloneWeekdaySymbols[n % 7] }
    static func letter(_ n: Int) -> String { Calendar.current.veryShortStandaloneWeekdaySymbols[n % 7] }
}

/// The exercises of one routine, with their targets.
struct RoutineEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let v: DataView
    let routineId: String
    @State private var editing: RoutineExercise?
    @State private var adding = false
    @State private var renaming = false
    @State private var confirmArchive = false

    var body: some View {
        if let routine = v.routine[routineId] {
            content(routine)
        } else {
            ContentUnavailableView("Routine Not Found", systemImage: "questionmark.circle")
        }
    }

    private func content(_ routine: Routine) -> some View {
        let items = v.exercises(of: routineId)
        return List {
            Section {
                ForEach(items) { item in
                    Button { editing = item } label: {
                        ExerciseRow(
                            name: v.exercise[item.exerciseId]?.label ?? "?",
                            detail: "\(item.targetSets.counted("set")) · \(item.repMin)–\(item.repMax) reps · \(v.exercise[item.exerciseId]?.primaryMuscle ?? "")",
                            catalogueId: v.exercise[item.exerciseId]?.catalogueId)
                    }
                }
                .onMove { from, to in model.perform { try $0.moveExercises(from: from, to: to, inRoutine: routineId) } }
                .onDelete { offsets in
                    if let i = offsets.first { model.perform { try $0.removeFromRoutine(items[i]) } }
                }
                Button("Add Exercise", systemImage: "plus") { adding = true }
            } footer: {
                Text(items.isEmpty ? "Add the exercises you want to do, in order." : "Tap to set sets and reps, swipe left to remove. Workouts you already logged don't change.")
            }
        }
        .navigationTitle(routine.name)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if items.count > 1 { EditButton() }
                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Rename", systemImage: "pencil") { renaming = true }
                    Button("Archive", systemImage: "archivebox", role: .destructive) { confirmArchive = true }
                }
            }
        }
        .sheet(item: $editing) { TargetForm(item: $0) }
        .sheet(isPresented: $adding) {
            ExercisePicker(gymId: v.lastGymId, used: Set(items.map(\.exerciseId))) { id in model.perform { try $0.addExercise(id, toRoutine: routineId) } }
        }
        .nameAlert("Rename Routine", isPresented: $renaming, name: routine.name) { name in
            var renamed = routine
            renamed.name = name
            try model.store.saveRoutine(renamed)
        }
        .confirmationDialog("Archive \(routine.name)?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Archive", role: .destructive) {
                if model.perform({ try $0.setArchived(true, routine) }) { dismiss() }
            }
        } message: {
            Text("It is taken off the schedule. Its workouts are kept.")
        }
    }
}

/// Target sets and reps of one exercise in a routine.
private struct TargetForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var item: RoutineExercise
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
            try model.store.updateTargets(item)
            model.syncNow()
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
