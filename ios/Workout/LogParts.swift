import SwiftUI
import WorkoutCore

// The pieces of WorkoutLogger.

/// Unsaved edits, extra rows and the set picked by hand, per exercise. Kept while moving between exercises.
struct LogState {
    var drafts: [String: [Int: SetValue]] = [:]
    var extraRows: [String: Int] = [:]
    var picked: [String: Int] = [:]
}

enum SetField: Hashable { case weight(Int), reps(Int) }

/// Where to scroll to while typing.
private let currentSetId = "current set"

/// The sets of one exercise: a line for each one done, a card for the current one, and a quiet line
/// for each one still to come.
struct SetList: View {
    @Environment(AppModel.self) private var model
    let v: DataView
    let exercise: Exercise
    let rows: [SetRow]
    /// From a routine, so there is a number of sets to do.
    let hasTarget: Bool
    @Binding var state: LogState
    var focus: FocusState<SetField?>.Binding
    let save: (Store, _ number: Int, _ weightKg: Double, _ reps: Int) throws -> Void
    @State private var removing: SetLog?
    @State private var savedCount = 0

    var body: some View {
        let current = rows.current(picked: state.picked[exercise.id])
        VStack(alignment: .leading, spacing: 12) {
            ForEach(rows) { row in
                if row.number == current?.number {
                    CurrentSetCard(
                        row: row, title: "Set \(row.number)" + (hasTarget ? " of \(rows.count)" : ""), weightStep: exercise.weightStep, focus: focus,
                        onEdit: { state.drafts[exercise.id, default: [:]][row.number] = $0 }, onSave: { log(row) }, onCancel: { close(row) },
                        onRemove: { removing = row.saved }
                    )
                    .id(currentSetId)
                } else if row.isDone {
                    done(row)
                } else {
                    upcoming(row)
                }
            }
            Button("Add set", systemImage: "plus") { state.extraRows[exercise.id, default: 0] += 1 }
                .fontWeight(.semibold)
                .padding(.horizontal, 14).frame(minHeight: 44)
        }
        .sensoryFeedback(.impact, trigger: savedCount)
        .confirmationDialog(
            "Remove set \(removing?.setNumber ?? 0)?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing
        ) { set in
            Button("Remove", role: .destructive) {
                if model.perform({ try $0.deleteSet(set) }) { close(number: set.setNumber) }
            }
        }
    }

    private func done(_ row: SetRow) -> some View {
        Button { pick(row) } label: {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").font(.title2)
                    .symbolRenderingMode(.palette).foregroundStyle(.cardBackground, .progress)
                ValueRow {
                    Text(row.saved.map { "\(Format.kg($0.weightKg)) kg × \($0.reps)" } ?? "").fontWeight(.semibold).monospacedDigit().foregroundStyle(.textPrimary)
                } value: {
                    if let gain = row.gain { ProgressTag(change: gain) }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 56)
            .background(.cardBackground, in: .rect(cornerRadius: 20))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Set \(row.number) done, \(row.saved?.short ?? "")" + (row.gain.map { ", \($0.spoken)" } ?? ""))
            .accessibilityHint("Opens the set to change or remove it")
        }
        .buttonStyle(.plain)
    }

    private func upcoming(_ row: SetRow) -> some View {
        Button { pick(row) } label: {
            HStack {
                Text("Set \(row.number)" + (row.saved == nil ? "" : " · not saved"))
                Spacer()
                if let kg = row.value.weightKg, let reps = row.value.reps { Text("\(Format.kg(kg)) × \(reps)").monospacedDigit() }
            }
            .foregroundStyle(.textSecondary)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 52)
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.track, lineWidth: 1.5) }
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Makes this the current set")
        }
        .buttonStyle(.plain)
    }

    private func pick(_ row: SetRow) {
        focus.wrappedValue = nil
        state.picked[exercise.id] = row.number
    }

    /// Back to the first set that isn't done, dropping the unsaved edit.
    private func close(_ row: SetRow) { close(number: row.number) }

    private func close(number: Int) {
        focus.wrappedValue = nil
        state.drafts[exercise.id]?[number] = nil
        state.picked[exercise.id] = nil
    }

    private func log(_ row: SetRow) {
        guard !row.isDone else { return close(row) } // reopened, but nothing changed
        guard let kg = row.value.weightKg, let reps = row.value.reps, model.perform({ try save($0, row.number, kg, reps) }) else { return }
        close(row)
        savedCount += 1
        model.rest.start(v.restSeconds(for: exercise))
    }
}

/// The set to log now, or a saved one opened again.
private struct CurrentSetCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let row: SetRow
    let title: String
    let weightStep: Double
    var focus: FocusState<SetField?>.Binding
    let onEdit: (SetValue) -> Void
    let onSave: () -> Void
    let onCancel: () -> Void
    let onRemove: () -> Void

    var body: some View {
        let n = row.number, value = row.value
        let fields = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 16))
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits {
                HStack(alignment: .firstTextBaseline) { heading; Spacer(); lastTime }
                VStack(alignment: .leading) { heading; lastTime }
            }
            fields {
                StepField(
                    label: "Set \(n) weight", unit: "kg", value: value.weightKg, step: weightStep, limit: 999, decimals: true, focus: focus, field: .weight(n)
                ) { onEdit(SetValue(weightKg: $0, reps: value.reps)) }
                StepField(label: "Set \(n) reps", unit: "reps", value: value.reps.map(Double.init), step: 1, limit: 100, focus: focus, field: .reps(n)) {
                    onEdit(SetValue(weightKg: value.weightKg, reps: Int($0)))
                }
            }
            Button(row.saved == nil ? "Log set \(n)" : "Save set \(n)", action: onSave)
                .font(.title3)
                .buttonStyle(PrimaryButtonStyle(minHeight: 60))
                .disabled(value.weightKg == nil || value.reps == nil)
            if row.saved != nil {
                HStack {
                    Button("Cancel", action: onCancel).frame(maxWidth: .infinity, minHeight: 44)
                    Button("Remove set", role: .destructive, action: onRemove).foregroundStyle(.destructive).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
        .padding(18)
        .background { RoundedRectangle(cornerRadius: 28).fill(.cardBackground).shadow(color: .black.opacity(0.08), radius: 12, y: 6) }
    }

    private var heading: some View { Text(title).font(.title3.bold()).foregroundStyle(.textPrimary).accessibilityAddTraits(.isHeader) }

    @ViewBuilder private var lastTime: some View {
        if let last = row.last { Text("Last time \(last.short)").font(.subheadline).monospacedDigit().foregroundStyle(.textSecondary) }
    }
}

/// A big value with − and + below. Tap the value to type; until something is typed, the old value stays.
struct StepField<Field: Hashable>: View {
    @ScaledMetric(relativeTo: .largeTitle) private var size = 52
    let label: String
    let unit: String
    let value: Double?
    let step: Double
    let limit: Double
    var decimals = false
    var focus: FocusState<Field?>.Binding
    let field: Field
    let onChange: (Double) -> Void
    @State private var typed = ""

    private var isFocused: Bool { focus.wrappedValue == field }
    private var shown: String { value.map(Format.kg) ?? "" }

    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                TextField(shown.isEmpty ? "–" : shown, text: Binding(get: { isFocused ? typed : shown }, set: type))
                    .focused(focus, equals: field)
                    .keyboardType(decimals ? .decimalPad : .numberPad)
                    .multilineTextAlignment(.center)
                    .font(.system(size: size, weight: .bold).monospacedDigit())
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(.textPrimary)
                    .frame(maxWidth: .infinity).frame(height: size * 1.15) // the same when a long number shrinks
                    .accessibilityLabel(label)
                    .accessibilityValue(shown)
                Text(unit).font(.subheadline).foregroundStyle(.textSecondary).accessibilityHidden(true)
            }
            HStack(spacing: 6) {
                button("minus", "Decrease") { onChange(clean((value ?? 0) - step)) }
                button("plus", "Increase") { onChange(clean((value ?? 0) + step)) }
            }
        }
        .onChange(of: isFocused) { typed = "" }
    }

    private func button(_ symbol: String, _ verb: String, _ action: @escaping () -> Void) -> some View {
        Button {
            focus.wrappedValue = nil
            action()
        } label: {
            Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(.control, in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel("\(verb) \(label)")
    }

    private func clean(_ n: Double) -> Double {
        let n = min(limit, max(0, n))
        return decimals ? (n * 100).rounded() / 100 : n.rounded()
    }

    private func type(_ text: String) {
        guard isFocused, text != typed else { return }
        typed = text
        if let n = Double(text.replacingOccurrences(of: ",", with: ".")), n.isFinite { onChange(clean(n)) }
    }
}

/// Moves a workout to another day.
struct WorkoutDateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var date: Date
    let onSave: (Date) throws -> Void
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker("Workout date", selection: $date, displayedComponents: .date).datePickerStyle(.graphical).padding(.horizontal)
            }
            .navigationTitle("Workout Date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .problemAlert($problem)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.screenBackground)
    }

    private func save() {
        do {
            try onSave(date)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// One bar per exercise: tap to jump.
struct ExerciseBars: View {
    enum Fill { case empty, started, done }
    let bars: [(id: String, name: String, fill: Fill)]
    let current: String?
    let onPick: (String) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(bars, id: \.id) { bar in
                Button { onPick(bar.id) } label: {
                    Capsule()
                        .fill(bar.id == current ? .accentColor : bar.fill == .done ? .textPrimary : bar.fill == .started ? .textPrimary.opacity(0.45) : Color.track)
                        .frame(height: bar.id == current ? 8 : 6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(bar.name)
                .accessibilityValue(bar.fill == .done ? "done" : bar.fill == .started ? "started" : "not started")
                .accessibilityAddTraits(bar.id == current ? .isSelected : [])
            }
        }
    }
}

struct ExerciseHeader: View {
    let exercise: Exercise
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(exercise.label).font(.title.bold()).foregroundStyle(.textPrimary).accessibilityAddTraits(.isHeader)
            Text(detail).font(.subheadline).foregroundStyle(.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The frame of a logger: scrolling content, with the rest timer and navigation pinned below.
struct LogScreen<Content: View, Footer: View>: View {
    @Environment(AppModel.self) private var model
    var focus: FocusState<SetField?>.Binding
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { content }.padding(.horizontal).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .task(id: focus.wrappedValue == nil) {
                guard focus.wrappedValue != nil else { return }
                // Once the keyboard is up, bring the whole card in view: the button to log the set is below the field.
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { withAnimation { proxy.scrollTo(currentSetId, anchor: .top) } }
            }
        }
        .background { Color.screenBackground.ignoresSafeArea() }
        .safeAreaInset(edge: .bottom) {
            if focus.wrappedValue == nil {
                VStack(spacing: 12) {
                    RestTimerView()
                    HStack(spacing: 10) { footer }
                }
                .padding(.horizontal).padding(.vertical, 12)
                .background(.screenBackground)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1) // or it would cover the sets
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus.wrappedValue = nil }.fontWeight(.semibold)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        // Keep the screen on during a workout.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

struct PreviousButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "chevron.left") }
            .buttonStyle(SecondaryButtonStyle())
            .frame(width: 64)
            .accessibilityLabel("Previous exercise")
    }
}
