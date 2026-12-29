import SwiftUI
import WorkoutCore

/// The Exercises tab: one list of your own exercises and the catalogue.
struct ExercisesView: View {
    @State private var creating: Exercise?

    var body: some View {
        NavigationStack {
            WithData { v in
                LibraryList(v: v) { creating = $0 } row: { row, label in
                    NavigationLink(value: route(row)) { label }.navigationLinkIndicatorVisibility(.hidden)
                }
            }
            .navigationTitle("Exercises")
            .toolbarTitleDisplayMode(.inlineLarge)
            .routes()
        }
        .sheet(item: $creating) { exercise in
            NavigationStack { ExerciseForm(exercise: exercise, showsCancel: true) }
        }
    }

    private func route(_ row: LibraryRow) -> Route {
        switch row {
        case .mine(let e): .exercise(id: e.id, range: .recent)
        case .entry(let e): .catalogue(id: e.id)
        }
    }
}

/// Your exercises and the catalogue, with search and filters. What a row does is up to the screen.
private struct LibraryList<Row: View>: View {
    let v: DataView
    /// Where you are training: exercises of this gym come first.
    var gymId: String?
    /// Exercises to leave out.
    var used: Set<String> = []
    let onCreate: (Exercise) -> Void
    @ViewBuilder let row: (LibraryRow, ExerciseRow) -> Row
    @State private var query = ""
    @State private var chosen = LibraryFilter()

    private var name: String { query.trimmingCharacters(in: .whitespaces) }
    private var filter: LibraryFilter { v.valid(chosen) }

    var body: some View {
        ScrollViewReader { scroll in
            CardList {
                if !v.gyms.isEmpty { gyms.id("top") }
                chips
                if name.isEmpty { groups } else { results }
            }
            .contentMargins(.top, 8, for: .scrollContent) // the search field is right above
            .onChange(of: chosen) { scroll.scrollTo("top", anchor: .bottom) } // "Show all" is far down the list
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, muscle or equipment")
        .searchPresentationToolbarBehavior(.avoidHidingContent) // + makes an exercise of what was typed
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
            if #available(iOS 26, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
            ToolbarItem(placement: .topBarTrailing) { Button("New Exercise", systemImage: "plus", action: create) }
        }
    }

    private func create() { onCreate(Exercise(name: name)) }

    // MARK: Filters

    @ViewBuilder private var gyms: some View {
        let picker = Picker("Gym", selection: Binding(get: { filter.gymId }, set: { chosen.gymId = $0 })) {
            Text("All gyms").tag(String?.none)
            ForEach(v.gyms) { Text($0.name).tag(Optional($0.id)) }
        }
        // More names than this don't fit next to each other.
        if v.gyms.count <= 3 { picker.segmentedRow() } else { picker.pickerStyle(.menu).tint(.textSecondary) }
    }

    private var chips: some View {
        // In a header, because a row cuts them off before the edge of the screen.
        Section {} header: {
            FilterChips(muscles: v.libraryMuscles(filter, excluding: used), filter: $chosen, offersMine: filter.gymId == nil)
                .textCase(nil).font(.body).listRowInsets(.init())
        }
    }

    /// Filled while it hides something: what is chosen in it isn't visible on the page.
    @ViewBuilder private var menu: some View {
        let isOn = filter.equipment != nil || filter.includeArchived
        let menu = Menu {
            Picker("Equipment", selection: $chosen.equipment) {
                Text("All equipment").tag(String?.none)
                ForEach(Catalogue.shared.equipment, id: \.self) { Text($0).tag(Optional($0)) }
            }
            .pickerStyle(.inline)
            Toggle("Show archived", isOn: $chosen.includeArchived)
        } label: {
            Label(isOn ? "Filter, on" : "Filter", systemImage: "line.3.horizontal.decrease").foregroundStyle(isOn ? .onAccent : .textPrimary)
        }
        if isOn { menu.buttonStyle(.borderedProminent) } else { menu }
    }

    // MARK: Rows

    @ViewBuilder private var groups: some View {
        let groups = v.library(filter, at: gymId, excluding: used)
        let recent = filter == LibraryFilter() ? v.recentlyUsed(5, excluding: used) : []
        if let gym = filter.gymId.flatMap({ v.gym[$0] }), !groups.isEmpty { note(gym, groups.flatMap(\.rows)) }
        if !recent.isEmpty {
            Section {
                CardTitle("Recently used")
                ForEach(recent, id: \.exercise.id) { item($0.exercise, date: $0.date) }
            }
        }
        ForEach(groups) { group in
            // Yours at a gym are few, so those are all listed.
            let rows = filter.muscle == nil && filter.gymId == nil && !filter.onlyMine ? group.short : group.rows
            Section {
                CardTitle(group.muscle)
                ForEach(rows) { item($0) }
                if rows.count < group.rows.count {
                    Button("Show all \(group.rows.count)") { chosen.muscle = group.muscle }
                        .fontWeight(.medium).accessibilityLabel("Show all \(group.rows.count) for \(group.muscle)")
                }
            }
        }
        if groups.isEmpty { nothing }
    }

    @ViewBuilder private var results: some View {
        let rows = v.search(name, filter, at: gymId, excluding: used)
        if let gym = filter.gymId.flatMap({ v.gym[$0] }), !rows.isEmpty { note(gym, rows) }
        if rows.isEmpty { nothing } else { Section { ForEach(rows) { item($0, showsMuscle: true) } } }
    }

    /// "8 at Puregym, 3 for any gym"
    private func note(_ gym: Gym, _ rows: [LibraryRow]) -> some View {
        let here = rows.count { if case .mine(let e) = $0 { v.homeGym(of: e) != nil } else { false } }
        let parts = [here > 0 ? "\(here) at \(gym.name)" : nil, rows.count > here ? "\(rows.count - here) for any gym" : nil]
        return Text(parts.compactMap(\.self).joined(separator: ", ")).font(.subheadline).foregroundStyle(.textSecondary).padding(.horizontal, 4).bareRow()
    }

    private func item(_ e: Exercise, date: Date) -> some View { row(.mine(e), label(e, [place(e), date.short])) }

    @ViewBuilder private func item(_ r: LibraryRow, showsMuscle: Bool = false) -> some View {
        switch r {
        case .mine(let e):
            row(r, label(e, [showsMuscle ? e.primaryMuscle : nil, place(e), e.archived ? "Archived" : nil])).opacity(e.archived ? 0.5 : 1)
        case .entry(let e):
            row(r, showsMuscle ? ExerciseRow(e) : ExerciseRow(name: e.name, detail: e.equipment, catalogueId: e.id, weight: .regular))
        }
    }

    /// Not repeated on every row while the list is about one gym.
    private func place(_ e: Exercise) -> String? {
        guard let gym = v.homeGym(of: e) else { return v.gyms.isEmpty ? nil : "Any gym" }
        return filter.gymId == nil ? gym.name : nil
    }

    private func label(_ e: Exercise, _ detail: [String?]) -> ExerciseRow {
        ExerciseRow(
            name: e.label, detail: detail.compactMap(\.self).joined(separator: " · "), catalogueId: e.catalogueId,
            value: v.tops(e.id, over: .allTime, at: .now).allTimeBest?.top.short ?? "–", weight: .semibold)
    }

    // MARK: Nothing found

    private var nothing: some View {
        let gym = filter.gymId.flatMap { v.gym[$0]?.name }
        // One step wider: the gym first, then everything else. What was typed stays.
        var wider = LibraryFilter()
        if gym != nil {
            wider = filter
            wider.gymId = nil
            wider.onlyMine = false // its chip is hidden while a gym is chosen
        }
        return ContentUnavailableView {
            Label(gym.map { name.isEmpty ? "Nothing at \($0)" : "No match at \($0)" } ?? "No Exercises Found", systemImage: "magnifyingglass")
        } description: {
            Text(gym.map { "None of your \($0) or any-gym exercises \(name.isEmpty ? "fit the other filters" : "match “\(name)”")." } ?? "Try another search or filter.")
        } actions: {
            if wider != filter {
                Button(gym == nil ? "Clear Filters" : name.isEmpty ? "Show All Gyms" : "Search All Gyms") { chosen = wider }.buttonStyle(PrimaryButtonStyle())
            }
            Button("New Exercise", action: create).buttonStyle(SecondaryButtonStyle())
        }
        .emptyState().bareRow()
    }
}

/// "Mine" and the muscles to filter by, in a row that scrolls sideways.
private struct FilterChips: View {
    let muscles: [String]
    @Binding var filter: LibraryFilter
    let offersMine: Bool

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if offersMine { chip("Mine", isOn: filter.onlyMine) { filter.onlyMine.toggle() }.padding(.trailing, 8) }
                    chip("All", isOn: filter.muscle == nil) { filter.muscle = nil }
                    ForEach(muscles, id: \.self) { muscle in chip(muscle, isOn: filter.muscle == muscle) { filter.muscle = muscle }.id(muscle) }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .onChange(of: filter.muscle) { _, muscle in withAnimation { scroll.scrollTo(muscle, anchor: .center) } }
        }
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(CapsuleButtonStyle(color: isOn ? .cardBackground : .textPrimary, fill: isOn ? .textPrimary : .cardBackground))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension SetLog {
    /// "80 × 8"
    var short: String { "\(Format.kg(weightKg)) × \(reps)" }
}

/// Add an exercise to a workout or a routine: the same list, but tapping picks. An entry from the catalogue
/// becomes one of your exercises.
struct ExercisePicker: View {
    /// One of yours from another gym, and the version for this gym it could be instead.
    private struct Choice { let picked: Exercise; let version: Exercise }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Where the workout is. nil for a routine: that can be done anywhere.
    let gymId: String?
    let used: Set<String>
    let onPick: (String) -> Void
    @State private var creating: Exercise?
    @State private var choice: Choice?
    @State private var problem: String?

    var body: some View {
        WithData { v in
            NavigationStack {
                LibraryList(v: v, gymId: gymId, used: used) { creating = $0 } row: { row, label in
                    Button { pick(row, v) } label: { label.contentShape(.rect) }
                }
                .confirmationDialog(
                    choice.map { "\($0.picked.label) is for \(gym(of: $0.picked, v))" } ?? "", isPresented: Binding(get: { choice != nil }, set: { if !$0 { choice = nil } }),
                    titleVisibility: .visible, presenting: choice
                ) { choice in
                    let here = gym(of: choice.version, v)
                    if choice.version.archived {
                        Button("Restore the \(here) One") { restore(choice.version) }
                    } else {
                        Button("Set Up One for \(here)") { creating = choice.version }
                    }
                    Button("Use the \(gym(of: choice.picked, v)) One") { pick(choice.picked.id) }
                } message: { choice in
                    Text("You are training at \(gym(of: choice.version, v)). One for each gym keeps their weights apart.")
                }
                .problemAlert($problem)
                .navigationTitle("Add Exercise")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .navigationDestination(item: $creating) { ExerciseForm(exercise: $0, onSave: pick) }
            }
        }
    }

    private func gym(of e: Exercise, _ v: DataView) -> String { v.homeGym(of: e)?.name ?? "any gym" }

    private func pick(_ row: LibraryRow, _ v: DataView) {
        switch row {
        case .mine(let e):
            if let version = v.versionToSetUp(of: e, at: gymId) { choice = Choice(picked: e, version: version) } else { pick(e.id) }
        case .entry(let entry):
            do { pick(try model.store.addFromCatalogue(entry)) } catch { problem = error.localizedDescription }
        }
    }

    private func restore(_ e: Exercise) {
        do {
            try model.store.setArchived(false, e)
            pick(e.id)
        } catch {
            problem = error.localizedDescription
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
            CardList {
                Section {
                    TextField("Name", text: $exercise.name)
                    TextField("Variant or brand, e.g. Hammer Strength", text: $exercise.variant)
                    GymPicker(v: v, gymId: exercise.gymId, noneLabel: "Any Gym", onPick: { exercise.gymId = $0 }) { name in
                        LabeledContent("Home gym") { Text(name).foregroundStyle(Color.textSecondary) }.contentShape(.rect)
                    }
                    .foregroundStyle(Color.textPrimary)
                } footer: {
                    Footnote("Filter the list on a gym to see its exercises and those for any gym. Use the variant to tell two versions of a lift apart.")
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
                        Footnote("Archived exercises are hidden from the list. Their history stays.")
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
