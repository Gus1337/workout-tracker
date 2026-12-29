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
        let next = v.upNext(at: .now).routine?.id
        Section {
            ForEach(v.routines) { routine in
                NavigationLink(value: Route.routine(id: routine.id)) {
                    ValueRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(routine.name).font(.title3.weight(.semibold)).foregroundStyle(.textPrimary)
                            Text(detail(routine)).font(.footnote).foregroundStyle(.textSecondary)
                        }
                    } value: {
                        if routine.id == next { Tag(text: "Next", color: .onAccent, fill: .accentColor) }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
                .swipeActions {
                    Button("Archive") { model.perform { try $0.setArchived(true, routine) } }.tint(.red)
                    Button("Duplicate") { duplicate(routine) }.tint(.gray)
                }
            }
            .onMove { from, to in model.perform { try $0.moveRoutines(from: from, to: to) } }
        }
        Section {
            // Not a Label: a list spaces its icon as if the row had a picture.
            Button { naming = true } label: { HStack(spacing: 8) { Image(systemName: "plus").accessibilityHidden(true); Text("New Routine") } }
                .buttonStyle(PrimaryButtonStyle())
                .bareRow()
                .nameAlert("New Routine", isPresented: $naming, name: "") { name in
                    open(try model.store.addRoutine(named: name))
                }
        } footer: {
            Footnote(v.routines.isEmpty ? "A routine is a workout you put together: its exercises, sets and reps." : "Swipe left on a routine to duplicate or archive it.")
        }
        if !archived.isEmpty {
            Section {
                CardTitle("Archived")
                ForEach(archived) { routine in
                    HStack {
                        Text(routine.name).foregroundStyle(.textSecondary)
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

    private func detail(_ routine: Routine) -> String {
        [v.exercises(of: routine.id).count.counted("exercise"), v.places(of: routine)].compactMap(\.self).joined(separator: " · ")
    }
}

extension DataView {
    /// Where a routine is in the schedule: "Mon, Thu" or "numbers 1 and 3 in rotation". nil when it isn't.
    fileprivate func places(of routine: Routine) -> String? {
        switch scheduleMode {
        case .week:
            let days = weekPlan.filter { $0.value.id == routine.id }.keys.sorted().map { Weekday.short($0) }
            return days.isEmpty ? nil : days.joined(separator: ", ")
        case .rotation:
            let numbers = rotationNumbers(of: routine.id).map(String.init)
            return numbers.isEmpty ? nil : "\(numbers.count == 1 ? "number" : "numbers") \(numbers.formatted(.list(type: .and))) in rotation"
        }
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
    @State private var editMode = EditMode.inactive

    var body: some View {
        if let routine = v.routine[routineId] {
            content(routine)
        } else {
            ContentUnavailableView("Routine Not Found", systemImage: "questionmark.circle").emptyState()
        }
    }

    private func content(_ routine: Routine) -> some View {
        let items = v.exercises(of: routineId)
        let sets = items.reduce(0) { $0 + $1.targetSets }
        return CardList {
            Section {
                ForEach(items) { item in
                    Button { editing = item } label: {
                        let exercise = v.exercise[item.exerciseId]
                        HStack(spacing: 12) {
                            ExerciseRow(
                                name: exercise?.label ?? "?", detail: exercise?.primaryMuscle ?? "", catalogueId: exercise?.catalogueId,
                                value: item.targetSets.counted("set"), valueDetail: "\(item.repMin)–\(item.repMax) reps")
                            Chevron()
                        }
                        .contentShape(.rect)
                    }
                }
                .onMove { from, to in model.perform { try $0.moveExercises(from: from, to: to, inRoutine: routineId) } }
                .onDelete { offsets in
                    if let i = offsets.first { model.perform { try $0.removeFromRoutine(items[i]) } }
                }
                Button("Add Exercise", systemImage: "plus") { adding = true }
            } header: {
                Text([items.count.counted("exercise"), sets.counted("set"), v.places(of: routine)].compactMap(\.self).joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.textSecondary).textCase(nil)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 10, trailing: 0)) // under the title
            } footer: {
                Footnote(items.isEmpty ? "Add the exercises you want to do, in order." : "Tap to change sets and reps, swipe left to remove. Logged workouts don't change.")
            }
        }
        .navigationTitle(routine.name)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if editMode.isEditing {
                    Button("Done") { withAnimation { editMode = .inactive } }
                } else { Menu("More", systemImage: "ellipsis.circle") {
                    if !items.isEmpty { Button("Edit", systemImage: "list.bullet") { withAnimation { editMode = .active } } }
                    Button("Rename", systemImage: "pencil") { renaming = true }
                    Button("Archive", systemImage: "archivebox", role: .destructive) { confirmArchive = true }
                } }
            }
        }
        .environment(\.editMode, $editMode)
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
                CardList {
                    Section {
                        if let exercise = v.exercise[item.exerciseId] { CardTitle(exercise.label) } // the bar would cut a long name off
                        Stepper(value: $item.targetSets, in: 1...10) { LabeledValue("Sets", "\(item.targetSets)") }
                        Stepper(value: $item.repMin, in: 1...100) { LabeledValue("Min reps", "\(item.repMin)") }
                            .onChange(of: item.repMin) { item.repMax = max(item.repMin, item.repMax) }
                        Stepper(value: $item.repMax, in: item.repMin...100) { LabeledValue("Max reps", "\(item.repMax)") }
                    }
                    if let exercise = v.exercise[item.exerciseId] {
                        Section {
                            NavigationLink("Edit Exercise") { ExerciseForm(exercise: exercise) }
                        } footer: { Footnote("Name, muscles, weight step and rest time.") }
                    }
                }
                .navigationTitle("Exercise")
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
