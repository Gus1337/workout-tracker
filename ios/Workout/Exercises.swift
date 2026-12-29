import SwiftUI
import WorkoutCore

/// The Exercises tab: your own exercises, and the catalogue to add more from.
struct ExercisesView: View {
    var body: some View {
        NavigationStack {
            WithData { ExerciseLibrary(v: $0) }
                .navigationTitle("Exercises")
                .routes()
        }
    }
}

/// Browse by muscle, or search yours and the catalogue at once.
private struct ExerciseLibrary: View {
    private enum Scope { case yours, catalogue }

    let v: DataView
    @State private var scope = Scope.yours
    @State private var query = ""
    @State private var muscle: String?
    @State private var equipment: String?
    @State private var showArchived = false
    @State private var creating: Exercise?

    private var name: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        CardList {
            if name.isEmpty {
                Picker("Show", selection: $scope) {
                    Text("Yours").tag(Scope.yours)
                    Text("Catalogue").tag(Scope.catalogue)
                }
                .segmentedRow()
                chips(scope == .yours ? v.libraryMuscles(keeping: muscle, includeArchived: showArchived) : v.muscles)
                switch scope {
                case .yours: yours
                case .catalogue: catalogue
                }
            } else {
                chips(v.muscles)
                results
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, muscle or equipment")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                filter
                Button("New Exercise", systemImage: "plus") { creating = Exercise(name: name) }
            }
        }
        .sheet(item: $creating) { exercise in
            NavigationStack { ExerciseForm(exercise: exercise, showsCancel: true) }
        }
    }

    private func chips(_ muscles: [String]) -> some View {
        // In a header, because a row cuts them off before the edge of the screen.
        Section {} header: { MuscleChips(muscles: muscles, selection: $muscle).textCase(nil).font(.body).listRowInsets(.init()) }
    }

    private var filter: some View {
        let isOn = equipment != nil || showArchived
        return Menu("Filter", systemImage: isOn ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") {
            Picker("Catalogue Equipment", selection: $equipment) {
                Text("All Equipment").tag(String?.none)
                ForEach(Catalogue.shared.equipment, id: \.self) { Text($0).tag(Optional($0)) }
            }
            .pickerStyle(.menu)
            Toggle("Show Archived", isOn: $showArchived)
            if isOn {
                Button("Clear Filters", systemImage: "xmark") {
                    equipment = nil
                    showArchived = false
                }
            }
        }
    }

    @ViewBuilder private var yours: some View {
        let groups = v.library(muscle: muscle, includeArchived: showArchived)
        ForEach(groups) { group in
            Section {
                CardTitle(group.muscle)
                ForEach(group.exercises) { mine($0, detail: $0.secondaryMuscle.map { "+ \($0)" }) }
            }
        }
        if groups.isEmpty { nothing("Add one from the catalogue, or tap + to make your own.") }
    }

    @ViewBuilder private var catalogue: some View {
        let entries = Catalogue.shared.search("", muscle: muscle, equipment: equipment)
        let linked = v.linkedCatalogueIds
        ForEach(knownMuscles, id: \.self) { muscle in
            let group = entries.filter { $0.primary == muscle }
            if !group.isEmpty { Section { CardTitle(muscle); ForEach(group) { entry($0, isMine: linked.contains($0.id)) } } }
        }
        if entries.isEmpty { nothing("Try another filter.") }
    }

    @ViewBuilder private var results: some View {
        let mine = v.search(name, muscle: muscle, includeArchived: showArchived)
        let entries = Catalogue.shared.search(name, muscle: muscle, equipment: equipment)
        let linked = v.linkedCatalogueIds
        if !mine.isEmpty { Section { CardTitle("Yours"); ForEach(mine) { self.mine($0, detail: $0.primaryMuscle) } } }
        if !entries.isEmpty { Section { CardTitle("Catalogue"); ForEach(entries) { entry($0, isMine: linked.contains($0.id)) } } }
        if mine.isEmpty && entries.isEmpty { nothing("Try another search or filter, or tap + to create “\(name)”.") }
    }

    private func nothing(_ hint: String) -> some View {
        ContentUnavailableView("No Exercises Found", systemImage: "magnifyingglass", description: Text(hint)).emptyState().listRowBackground(Color.clear)
    }

    private func mine(_ e: Exercise, detail: String?) -> some View {
        NavigationLink(value: Route.exercise(id: e.id, range: .recent)) {
            ExerciseRow(
                name: e.label, detail: [detail, v.homeGym(of: e)?.name, e.archived ? "Archived" : nil].compactMap(\.self).joined(separator: " · "),
                catalogueId: e.catalogueId, value: v.tops(e.id, over: .allTime, at: .now).allTimeBest?.top.short ?? "–")
            .opacity(e.archived ? 0.5 : 1)
        }
    }

    private func entry(_ entry: CatalogueEntry, isMine: Bool) -> some View {
        NavigationLink(value: Route.catalogue(id: entry.id)) {
            HStack {
                ExerciseRow(entry)
                Spacer()
                if isMine { Image(systemName: "checkmark").foregroundStyle(.progress).accessibilityLabel("In your exercises") }
            }
            .accessibilityElement(children: .combine)
            .accessibilityRemoveTraits(.isSelected) // the checkmark symbol adds it
        }
    }
}

/// Muscles to filter by, in a row that scrolls sideways.
private struct MuscleChips: View {
    let muscles: [String]
    @Binding var selection: String?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("All", nil)
                ForEach(muscles, id: \.self) { chip($0, $0) }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func chip(_ title: String, _ muscle: String?) -> some View {
        let isOn = selection == muscle
        return Button(title) { selection = muscle }
            .buttonStyle(CapsuleButtonStyle(color: isOn ? .cardBackground : .textPrimary, fill: isOn ? .textPrimary : .cardBackground))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension SetLog {
    /// "80 × 8"
    var short: String { "\(Format.kg(weightKg)) × \(reps)" }
}

/// Add an exercise to a workout or a routine: search yours and the catalogue, then tap; or create a new one.
struct ExercisePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let gymId: String?
    let used: Set<String>
    let onPick: (String) -> Void
    @State private var query = ""
    @State private var creating: Exercise?
    @State private var problem: String?

    var body: some View {
        WithData { v in
            NavigationStack {
                let name = query.trimmingCharacters(in: .whitespaces)
                CardList {
                    Section {
                        Button(name.isEmpty ? "New Exercise" : "Create “\(name)”", systemImage: "plus") { creating = Exercise(name: name) }
                    }
                    Section {
                        ForEach(v.pickable(at: gymId, excluding: used, matching: query)) { exercise in
                            Button { pick(exercise.id) } label: {
                                ExerciseRow(
                                    name: exercise.label, detail: [exercise.primaryMuscle, v.homeGym(of: exercise)?.name].compactMap(\.self).joined(separator: " · "),
                                    catalogueId: exercise.catalogueId)
                            }
                        }
                    } footer: {
                        if name.isEmpty { Footnote("Search to find \(Catalogue.shared.entries.count) more in the catalogue.") }
                    }
                    if !name.isEmpty {
                        // Without the ones you have: those are listed above, or already in the workout.
                        let entries = Catalogue.shared.search(name, excluding: v.linkedCatalogueIds)
                        if !entries.isEmpty {
                            Section {
                                CardTitle("From the catalogue")
                                ForEach(entries) { entry in Button { add(entry) } label: { ExerciseRow(entry) } }
                            }
                        }
                    }
                }
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, muscle or gym")
                .problemAlert($problem)
                .navigationTitle("Add Exercise")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .navigationDestination(item: $creating) { ExerciseForm(exercise: $0, onSave: pick) }
            }
        }
    }

    private func add(_ entry: CatalogueEntry) {
        do { pick(try model.store.addFromCatalogue(entry)) } catch { problem = error.localizedDescription }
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
            CardList {
                Section {
                    TextField("Name", text: $exercise.name)
                    TextField("Variant or brand, e.g. Hammer Strength", text: $exercise.variant)
                    GymPicker(v: v, gymId: exercise.gymId, noneLabel: "Any Gym", onPick: { exercise.gymId = $0 }) { name in
                        LabeledContent("Home gym") { Text(name).foregroundStyle(Color.textSecondary) }.contentShape(.rect)
                    }
                    .foregroundStyle(Color.textPrimary)
                } footer: {
                    Footnote("A home gym lists the exercise first when you train there.")
                }
                Section {
                    CardTitle("Muscles")
                    Picker("Primary", selection: $exercise.primaryMuscle) { ForEach(v.muscles, id: \.self) { Text($0) } }
                        .tint(.textSecondary)
                    Picker("Secondary", selection: $exercise.secondaryMuscle) {
                        Text("None").tag(String?.none)
                        ForEach(v.muscles, id: \.self) { Text($0).tag(Optional($0)) }
                    }
                    .tint(.textSecondary)
                }
                Section {
                    NavigationLink { CatalogueLinkPicker(catalogueId: $exercise.catalogueId) } label: {
                        LabeledValue("Catalogue entry", exercise.catalogueId.flatMap { Catalogue.shared[$0]?.name } ?? "None")
                    }
                } footer: {
                    Footnote("Adds a picture and how-to steps. Name and muscles stay yours.")
                }
                Section {
                    CardTitle("Logging")
                    Stepper(value: $exercise.weightStep, in: 0.25...50, step: 0.25) {
                        LabeledValue("Weight step", "\(Format.kg(exercise.weightStep)) kg")
                    }
                    let standard = v.data.settings?.restSeconds ?? 120
                    Toggle("Default rest (\(standard.asRest))", isOn: Binding(get: { exercise.restSeconds == nil }, set: { exercise.restSeconds = $0 ? nil : standard }))
                    if let rest = exercise.restSeconds {
                        Stepper(value: Binding(get: { rest }, set: { exercise.restSeconds = $0 }), in: 0...1800, step: 15) {
                            LabeledValue("Rest", rest.asRest)
                        }
                    }
                }
                if let saved {
                    Section {
                        if saved.archived {
                            Button("Restore Exercise") { setArchived(false, saved) }
                        } else {
                            Button("Archive Exercise", role: .destructive) { confirmArchive = true }
                                .foregroundStyle(.destructive)
                                .confirmationDialog("Archive \(saved.label)?", isPresented: $confirmArchive, titleVisibility: .visible) {
                                    Button("Archive", role: .destructive) { setArchived(true, saved) }
                                }
                        }
                    } footer: {
                        Footnote("Archived exercises are hidden from the library and pickers. Their history stays.")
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
