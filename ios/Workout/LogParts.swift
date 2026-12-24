import SwiftUI
import WorkoutCore

// Pieces shared by the planned and the freestyle logger.

/// Unsaved edits and extra rows per exercise, kept while moving between exercises.
struct LogState {
    var drafts: [String: [Int: SetValue]] = [:]
    var extraRows: [String: Int] = [:]
}

enum SetField: Hashable { case weight(Int), reps(Int) }

/// The set rows of one exercise, with save / remove and "Add Set".
struct SetTable: View {
    @Environment(AppModel.self) private var model
    let v: DataView
    let exercise: Exercise
    let logged: [SetLog]
    let last: [SetLog]
    let baseRows: Int
    var fallback = SetValue()
    @Binding var state: LogState
    var focus: FocusState<SetField?>.Binding
    let save: (Store, _ number: Int, _ weightKg: Double, _ reps: Int) throws -> Void
    @State private var removing: SetLog?
    @State private var savedCount = 0

    var body: some View {
        let id = exercise.id
        let rows = SetRow.rows(
            count: baseRows + (state.extraRows[id] ?? 0), drafts: state.drafts[id] ?? [:], logged: logged, last: last, fallback: fallback)
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("Set").frame(width: 24)
                Text("kg").frame(maxWidth: .infinity)
                Text("Reps").frame(width: 122)
                Color.clear.frame(width: 48, height: 1)
            }
            .font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    self.row(row)
                    if row.beatsLast {
                        Label("Beat last time", systemImage: "arrow.up").font(.footnote.weight(.medium)).foregroundStyle(.tint).padding(.leading, 32)
                    }
                }
            }
            Button("Add Set", systemImage: "plus") { state.extraRows[id, default: 0] += 1 }
                .frame(minHeight: 44)
        }
        .sensoryFeedback(.impact, trigger: savedCount)
        .confirmationDialog(
            "Remove set \(removing?.setNumber ?? 0)?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing
        ) { set in
            Button("Remove", role: .destructive) { model.perform { try $0.deleteSet(set) } }
        }
    }

    private func row(_ row: SetRow) -> some View {
        let n = row.number, value = row.value
        return HStack(spacing: 8) {
            Text("\(n)").monospacedDigit().foregroundStyle(.secondary).frame(width: 24)
            StepField(
                label: "Set \(n) weight", value: value.weightKg, step: exercise.weightStep, limit: 999, decimals: true, dim: !row.isDone,
                focus: focus, field: .weight(n)
            ) { edit(n, SetValue(weightKg: $0, reps: value.reps)) }
            StepField(
                label: "Set \(n) reps", value: value.reps.map(Double.init), step: 1, limit: 100, dim: !row.isDone,
                focus: focus, field: .reps(n)
            ) { edit(n, SetValue(weightKg: value.weightKg, reps: Int($0))) }
            .frame(width: 122)
            Button { tap(row) } label: {
                Image(systemName: "checkmark")
                    .font(.body.bold())
                    .foregroundStyle(row.isDone ? AnyShapeStyle(Color(.systemBackground)) : AnyShapeStyle(.secondary))
                    .frame(width: 48, height: 52)
                    .background(row.isDone ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)), in: .rect(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(value.weightKg == nil || value.reps == nil)
            .accessibilityLabel(row.isDone ? "Set \(n) saved" : "Save set \(n)")
            .accessibilityRemoveTraits(.isSelected) // the checkmark symbol adds it to every row
            .accessibilityHint(row.isDone ? "Removes the set" : "")
        }
    }

    private func edit(_ number: Int, _ value: SetValue) { state.drafts[exercise.id, default: [:]][number] = value }

    private func tap(_ row: SetRow) {
        focus.wrappedValue = nil
        if row.isDone {
            removing = row.saved
        } else if let kg = row.value.weightKg, let reps = row.value.reps,
                  model.perform({ try save($0, row.number, kg, reps) }) {
            state.drafts[exercise.id]?[row.number] = nil
            savedCount += 1
            model.rest.start(v.restSeconds(for: exercise))
        }
    }
}

/// − value + control. Tap the value to type; until something is typed, the old value stays.
private struct StepField: View {
    let label: String
    let value: Double?
    let step: Double
    let limit: Double
    var decimals = false
    let dim: Bool
    var focus: FocusState<SetField?>.Binding
    let field: SetField
    let onChange: (Double) -> Void
    @State private var typed = ""

    private var isFocused: Bool { focus.wrappedValue == field }
    private var shown: String { value.map(Format.kg) ?? "" }

    var body: some View {
        HStack(spacing: 0) {
            button("minus", "Decrease") { onChange(clean((value ?? 0) - step)) }
            TextField(shown.isEmpty ? "–" : shown, text: Binding(get: { isFocused ? typed : shown }, set: type))
                .focused(focus, equals: field)
                .keyboardType(decimals ? .decimalPad : .numberPad)
                .multilineTextAlignment(.center)
                .font(.title3.monospacedDigit())
                .minimumScaleFactor(0.7)
                .foregroundStyle(dim ? .secondary : .primary)
                .frame(maxWidth: .infinity, minHeight: 52)
                .accessibilityLabel(label)
                .accessibilityValue(shown)
            button("plus", "Increase") { onChange(clean((value ?? 0) + step)) }
        }
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
        .onChange(of: isFocused) { typed = "" }
    }

    private func button(_ symbol: String, _ verb: String, _ action: @escaping () -> Void) -> some View {
        Button {
            focus.wrappedValue = nil
            action()
        } label: {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 38, height: 52).contentShape(.rect)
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

/// Date and gym of a workout.
struct SessionMeta: View {
    let v: DataView
    let startedAt: Date?
    let gymId: String?
    let onDate: (Date) -> Void
    let onGym: (String?) -> Void

    var body: some View {
        HStack {
            DatePicker("Workout date", selection: Binding(get: { startedAt ?? .now }, set: { onDate($0) }), displayedComponents: .date)
                .labelsHidden()
            GymPicker(v: v, gymId: gymId, onPick: onGym) { name in
                Label(name, systemImage: "mappin.and.ellipse")
                    .lineLimit(1)
                    .padding(.horizontal, 12).frame(minHeight: 34)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))
            }
            Spacer(minLength: 0)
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
                        .fill(bar.fill == .done ? AnyShapeStyle(.tint) : bar.fill == .started ? AnyShapeStyle(.tint.opacity(0.45)) : AnyShapeStyle(.quaternary))
                        .overlay { if bar.id == current { Capsule().strokeBorder(.tint, lineWidth: 1.5) } }
                        .frame(height: bar.id == current ? 10 : 6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(bar.name)
                .accessibilityAddTraits(bar.id == current ? .isSelected : [])
            }
        }
    }
}

struct ExerciseHeader: View {
    let exercise: Exercise
    let detail: String
    let last: [SetLog]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(exercise.label).font(.title.bold())
            Text(detail).foregroundStyle(.secondary)
            Text("Last time \(Text(last.isEmpty ? "new" : Format.summary(last)).foregroundStyle(.primary))")
                .monospacedDigit().foregroundStyle(.secondary).padding(.top, 4)
        }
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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }.padding(.horizontal).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .bottom) {
            if focus.wrappedValue == nil {
                VStack(spacing: 14) {
                    RestTimerView()
                    HStack(spacing: 10) { footer }
                }
                .padding(.horizontal).padding(.vertical, 12)
                .background(.bar)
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
