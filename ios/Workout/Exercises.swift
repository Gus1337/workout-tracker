import SwiftUI
import WorkoutCore

/// Every exercise, searchable and grouped by primary muscle. Tap one for its progress and settings.
struct ExerciseLibrary: View {
    let v: DataView
    @State private var query = ""
    @State private var muscle: String?
    @State private var showArchived = false
    @State private var creating: Exercise?

    var body: some View {
        let groups = v.library(matching: query, muscle: muscle, includeArchived: showArchived)
        List(groups) { group in
            Section(group.muscle) {
                ForEach(group.exercises) { exercise in
                    NavigationLink(value: Route.exercise(id: exercise.id, range: .mesocycle)) { row(exercise) }
                }
            }
        }
        .overlay {
            if groups.isEmpty {
                ContentUnavailableView("No Exercises Found", systemImage: "magnifyingglass", description: Text("Try another search or filter."))
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, muscle or gym")
        .navigationTitle("Exercises")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu("Filter", systemImage: muscle == nil && !showArchived ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") {
                    Picker("Muscle", selection: $muscle) {
                        Text("All Muscles").tag(String?.none)
                        ForEach(v.library(includeArchived: showArchived).map(\.muscle), id: \.self) { Text($0).tag(Optional($0)) }
                    }
                    Toggle("Show Archived", isOn: $showArchived)
                }
                Button("New Exercise", systemImage: "plus") { creating = Exercise(name: query.trimmingCharacters(in: .whitespaces)) }
            }
        }
        .sheet(item: $creating) { exercise in
            NavigationStack { ExerciseForm(exercise: exercise, showsCancel: true) }
        }
    }

    private func row(_ e: Exercise) -> some View {
        let detail = [e.secondaryMuscle.map { "+ \($0)" }, v.homeGym(of: e)?.name, e.archived ? "Archived" : nil].compactMap(\.self).joined(separator: " · ")
        return HStack {
            VStack(alignment: .leading) {
                Text(e.label)
                if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(v.lifetimeTops(e.id).allTimeBest?.top.short ?? "–").monospacedDigit().foregroundStyle(.secondary).fixedSize()
        }
        .opacity(e.archived ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }
}

extension SetLog {
    /// "80 × 8"
    var short: String { "\(Format.kg(weightKg)) × \(reps)" }
}

/// Add an exercise to a workout or a day: search, then tap; or create a new one.
struct ExercisePicker: View {
    @Environment(\.dismiss) private var dismiss
    let gymId: String?
    let used: Set<String>
    let onPick: (String) -> Void
    @State private var query = ""
    @State private var creating: Exercise?

    var body: some View {
        WithData { v in
            NavigationStack {
                List {
                    Section {
                        let name = query.trimmingCharacters(in: .whitespaces)
                        Button(name.isEmpty ? "New Exercise" : "Create “\(name)”", systemImage: "plus") { creating = Exercise(name: name) }
                    }
                    Section {
                        ForEach(v.pickable(at: gymId, excluding: used, matching: query)) { exercise in
                            Button { pick(exercise.id) } label: {
                                VStack(alignment: .leading) {
                                    Text(exercise.label).foregroundStyle(Color.primary)
                                    Text([exercise.primaryMuscle, v.homeGym(of: exercise)?.name].compactMap(\.self).joined(separator: " · "))
                                        .font(.footnote).foregroundStyle(Color.secondary)
                                }
                            }
                        }
                    }
                }
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, muscle or gym")
                .navigationTitle("Add Exercise")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .navigationDestination(item: $creating) { ExerciseForm(exercise: $0, onSave: pick) }
            }
        }
    }

    private func pick(_ id: String) {
        onPick(id)
        dismiss()
    }
}

/// Library exercise settings. Changes apply everywhere the exercise is used.
struct ExerciseForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var exercise: Exercise
    var showsCancel = false
    var onSave: ((String) -> Void)?
    @State private var problem: String?
    @State private var confirmArchive = false

    var body: some View {
        WithData { v in
            let saved = v.exercise[exercise.id]
            Form {
                Section {
                    TextField("Name", text: $exercise.name)
                    TextField("Variant or brand, e.g. Hammer Strength", text: $exercise.variant)
                    GymPicker(v: v, gymId: exercise.gymId, noneLabel: "Any Gym", onPick: { exercise.gymId = $0 }) { name in
                        LabeledContent("Home gym") { Text(name).foregroundStyle(Color.secondary) }.contentShape(.rect)
                    }
                    .foregroundStyle(Color.primary)
                } footer: {
                    Text("A home gym lists the exercise first when you train there.")
                }
                Section("Muscles") {
                    Picker("Primary", selection: $exercise.primaryMuscle) { ForEach(v.muscles, id: \.self) { Text($0) } }
                    Picker("Secondary", selection: $exercise.secondaryMuscle) {
                        Text("None").tag(String?.none)
                        ForEach(v.muscles, id: \.self) { Text($0).tag(Optional($0)) }
                    }
                }
                Section("Logging") {
                    Stepper(value: $exercise.weightStep, in: 0.25...50, step: 0.25) {
                        LabeledContent("Weight step", value: "\(Format.kg(exercise.weightStep)) kg")
                    }
                    let standard = v.data.settings?.restSeconds ?? 120
                    Toggle("Default rest (\(standard.asRest))", isOn: Binding(get: { exercise.restSeconds == nil }, set: { exercise.restSeconds = $0 ? nil : standard }))
                    if let rest = exercise.restSeconds {
                        Stepper(value: Binding(get: { rest }, set: { exercise.restSeconds = $0 }), in: 0...1800, step: 15) {
                            LabeledContent("Rest", value: rest.asRest)
                        }
                    }
                }
                if let saved {
                    Section {
                        if saved.archived {
                            Button("Restore Exercise") { setArchived(false, saved) }
                        } else {
                            Button("Archive Exercise", role: .destructive) { confirmArchive = true }
                                .confirmationDialog("Archive \(saved.label)?", isPresented: $confirmArchive, titleVisibility: .visible) {
                                    Button("Archive", role: .destructive) { setArchived(true, saved) }
                                }
                        }
                    } footer: {
                        Text("Archived exercises are hidden from the library and pickers. Their history stays.")
                    }
                }
            }
            .navigationTitle(saved == nil ? "New Exercise" : "Edit Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsCancel { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .problemAlert($problem)
        }
    }

    private func save() {
        attempt { try model.store.saveExercise(exercise) }
    }

    /// Only the archived flag changes: unsaved edits in the form are dropped.
    private func setArchived(_ archived: Bool, _ saved: Exercise) {
        attempt { try model.store.setArchived(archived, saved) }
    }

    /// Errors show here, not through the model: its alert can't open on top of a sheet.
    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
            model.syncNow()
            if let onSave { onSave(exercise.id) } else { dismiss() }
        } catch {
            problem = error.localizedDescription
        }
    }
}

extension Int {
    /// Seconds as "2:00", or "Off".
    var asRest: String { self == 0 ? "Off" : Duration.seconds(self).formatted(.time(pattern: .minuteSecond)) }
}
