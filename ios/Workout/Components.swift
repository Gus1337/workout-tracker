import SwiftUI
import WorkoutCore

/// Screens that can be opened from any tab.
enum Route: Hashable {
    /// A new workout from a routine, or the one in progress.
    case start(routineId: String)
    case workout(sessionId: String)
    case workouts
    case routine(id: String)
    case exercise(id: String, range: ProgressRange)
    case catalogue(id: String)
    case weight
    case settings
}

extension View {
    /// Put on the first screen of each tab.
    func routes() -> some View {
        navigationDestination(for: Route.self) { route in
            if route == .settings { SettingsView() } else if route == .weight { WeightHistoryView() } else { WithData { v in
                switch route {
                case .start(let id): WorkoutLogger(v: v, routineId: id)
                case .workout(let id): WorkoutLogger(v: v, sessionId: id)
                case .workouts: WorkoutList(v: v)
                case .routine(let id): RoutineEditor(v: v, routineId: id)
                case .exercise(let id, let range): ExerciseProgress(v: v, exerciseId: id, range: range)
                case .catalogue(let id): if let entry = Catalogue.shared[id] { CatalogueEntryView(v: v, entry: entry) }
                case .settings, .weight: EmptyView()
                }
            } }
        }
    }

    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.cardBackground, in: .rect(cornerRadius: 24))
    }

    func problemAlert(_ problem: Binding<String?>) -> some View {
        alert("Something Went Wrong", isPresented: Binding(get: { problem.wrappedValue != nil }, set: { if !$0 { problem.wrappedValue = nil } })) {} message: {
            Text(problem.wrappedValue ?? "")
        }
    }
}

/// Shows its content once there is data on the phone.
struct WithData<Content: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let content: (DataView) -> Content

    var body: some View {
        if let view = model.store.view {
            content(view)
        } else if model.store.status == .offline {
            ContentUnavailableView {
                Label("No Data Yet", systemImage: "wifi.slash")
            } description: {
                Text(model.store.syncError ?? "Connect to the internet once to download your plan.")
            } actions: {
                Button("Try Again") { Task { await model.store.sync(pull: true) } }.foregroundStyle(.tint)
            }
            .emptyState()
        } else {
            ProgressView("Downloading your plan…").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Filled, full-width button. The system one puts white text on the accent colour, which is too
/// light for that in dark mode.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var minHeight: CGFloat = 54

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .multilineTextAlignment(.center)
            .foregroundStyle(.onAccent)
            .padding(.horizontal).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .background(.tint, in: .rect(cornerRadius: 18))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
    }
}

/// The quieter one. Inside a card it needs the darker `control` fill to stand out.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var fill = Color.cardBackground

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .multilineTextAlignment(.center)
            .foregroundStyle(configuration.role == .destructive ? .destructive : .textPrimary)
            .padding(.horizontal).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(fill, in: .rect(cornerRadius: 18))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.6 : 1)
    }
}

/// A small grey button.
struct ControlButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(.textPrimary)
            .frame(minWidth: 44, minHeight: 44)
            .background(.control, in: .rect(cornerRadius: 14))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension View {
    /// Primary while it is the thing to do now, secondary otherwise.
    @ViewBuilder func actionButton(isPrimary: Bool) -> some View {
        if isPrimary { buttonStyle(PrimaryButtonStyle()) } else { buttonStyle(SecondaryButtonStyle()) }
    }
}

/// A capsule inside a row. In the accent colour when it is the thing to do now.
struct CapsuleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var color = Color.onAccent
    var fill = Color.accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(color)
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .background(fill, in: .capsule)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
    }
}

/// A List in the app's colours, where every section is a card.
struct CardList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        List { Group { content }.listRowBackground(Color.cardBackground) }
            .listSectionSpacing(12)
            .environment(\.defaultMinListRowHeight, 10) // for the card titles; other rows are taller by themselves
            .scrollContentBackground(.hidden)
            .background(.screenBackground)
    }
}

/// LabeledContent with its value in `textSecondary`: the system's grey is too faint.
struct LabeledValue: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View { LabeledContent(label) { Text(value).monospacedDigit().foregroundStyle(.textSecondary) } }
}

extension View {
    /// The app's colours for a ContentUnavailableView: the system's grey is too faint.
    func emptyState() -> some View { foregroundStyle(.textPrimary, .textSecondary) }
}

/// Small print below a card.
struct Footnote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View { Text(text).foregroundStyle(.textSecondary) }
}

/// The heading of a card, as its first row.
struct CardTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.headline).foregroundStyle(.textPrimary)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 16, leading: 20, bottom: 2, trailing: 20))
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// For a row that isn't on a card, such as a button or a segmented control.
    func bareRow() -> some View {
        listRowBackground(Color.clear).listRowInsets(.init()).listRowSeparator(.hidden)
    }

    /// For a segmented picker on a row of its own. VoiceOver can't reach its options in a lower row.
    func segmentedRow() -> some View {
        pickerStyle(.segmented).frame(minHeight: 44).bareRow()
    }
}

/// Text with a value to its right, or below it when the text is so large that both would be squeezed.
struct ValueRow<Text: View, Value: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var alignment = VerticalAlignment.center
    @ViewBuilder let text: Text
    @ViewBuilder let value: Value

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(alignment: alignment, spacing: 12))
        layout {
            text.frame(maxWidth: .infinity, alignment: .leading)
            value
        }
    }
}

/// Short text on a rounded background.
struct Tag: View {
    let text: String
    let color: Color
    let fill: Color

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(fill, in: .capsule)
            .fixedSize()
    }
}

/// A value on the right of a row, with a line below it.
struct ValueStack: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let value: String
    var detail: String?
    var detailColor = Color.textSecondary
    /// What VoiceOver says for the detail, when it isn't readable as it is.
    var spokenDetail: String?

    var body: some View {
        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
            Text(value).fontWeight(.medium).foregroundStyle(.textPrimary)
            if let detail { Text(detail).font(.footnote.weight(.medium)).foregroundStyle(detailColor).accessibilityLabel(spokenDetail ?? detail) }
        }
        .monospacedDigit()
        .fixedSize()
    }
}

/// For a row that opens something but is a button, so the system doesn't add one.
struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.textSecondary).accessibilityHidden(true)
    }
}

/// "↑ 2.5 kg". The arrow is there so that colour isn't the only sign of a gain. A loss is grey, not red.
struct ProgressTag: View {
    let change: SetChange

    var body: some View {
        Tag(text: change.short, color: change.isGain ? .progress : .textSecondary, fill: change.isGain ? .progressSoft : .control)
            .accessibilityLabel(change.spoken)
    }
}

extension SetChange {
    /// "↑ 2.5 kg"
    var short: String {
        let amount = switch self {
        case .weight(let kg): "\(Format.kg(abs(kg))) kg"
        case .reps(let n): abs(n).counted("rep")
        }
        return (isGain ? "↑ " : "↓ ") + amount
    }

    /// "Up 2.5 kilograms"
    var spoken: String {
        let amount = switch self {
        case .weight(let kg): "\(Format.kg(abs(kg))) \(abs(kg) == 1 ? "kilogram" : "kilograms")"
        case .reps(let n): abs(n).counted("rep")
        }
        return (isGain ? "Up " : "Down ") + amount
    }
}

/// Nothing when all is synced, otherwise how many changes are waiting or were refused.
struct SyncBadge: View {
    @Environment(AppModel.self) private var model
    @State private var showRefused = false

    var body: some View {
        let store = model.store
        let refused = store.rejected
        let waiting = store.outbox.count - refused.count
        Group {
            if !refused.isEmpty {
                Button { showRefused = true } label: {
                    Label("\(refused.count) not accepted by the server", systemImage: "exclamationmark.icloud").frame(minHeight: 44).contentShape(.rect)
                }
                .foregroundStyle(.destructive)
            } else if waiting > 0 {
                Button { model.syncNow() } label: {
                    Label("^[\(waiting) change](inflect: true) saved on phone", systemImage: "iphone").frame(minHeight: 44).contentShape(.rect)
                }
                .foregroundStyle(.textSecondary)
            }
        }
        .font(.footnote)
        .labelStyle(.titleAndIcon) // a List would colour the icon blue
        .alert("Not Accepted by the Server", isPresented: $showRefused) {
            Button("Try Again") { model.syncNow() }
            Button("Discard Changes", role: .destructive) { model.perform { try $0.discardRejected() } }
            Button("Close", role: .cancel) {}
        } message: {
            Text(Set(refused.compactMap(\.error)).sorted().joined(separator: "\n"))
        }
    }
}

/// The gyms to choose from, inside a menu. The view around the menu asks for the name of a new one.
struct GymOptions: View {
    let v: DataView
    let gymId: String?
    var noneLabel = "No Gym"
    let onPick: (String?) -> Void
    let onNew: () -> Void

    var body: some View {
        Picker("Gym", selection: Binding(get: { gymId.flatMap { v.gym[$0]?.id } }, set: { onPick($0) })) {
            Text(noneLabel).tag(String?.none)
            ForEach(v.gyms) { Text($0.name).tag(Optional($0.id)) }
        }
        .pickerStyle(.inline).labelsHidden()
        Button("New Gym…", systemImage: "plus", action: onNew)
    }
}

/// Pick a gym, or add one by name right here.
struct GymPicker<Label: View>: View {
    @Environment(AppModel.self) private var model
    let v: DataView
    let gymId: String?
    var noneLabel = "No Gym"
    let onPick: (String?) -> Void
    @ViewBuilder let label: (String) -> Label
    @State private var adding = false

    var body: some View {
        let current = gymId.flatMap { v.gym[$0] } // nil also for a gym deleted on another device
        Menu {
            GymOptions(v: v, gymId: gymId, noneLabel: noneLabel, onPick: onPick) { adding = true }
        } label: {
            label(current?.name ?? noneLabel)
        }
        .gymNameAlert(isPresented: $adding, gym: nil) { onPick($0.id) }
    }
}

extension View {
    /// Asks for a name, then adds a gym or renames the given one.
    func gymNameAlert(isPresented: Binding<Bool>, gym: Gym?, onSave: @escaping (Gym) -> Void = { _ in }) -> some View {
        modifier(GymNameAlert(isPresented: isPresented, gym: gym, onSave: onSave))
    }

    /// Asks for a name and saves it. Nothing happens when it is left empty.
    func nameAlert(_ title: String, isPresented: Binding<Bool>, name: String, save: @escaping (String) throws -> Void) -> some View {
        modifier(NameAlert(title: title, isPresented: isPresented, original: name, save: save))
    }
}

private struct GymNameAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    let gym: Gym?
    let onSave: (Gym) -> Void

    func body(content: Content) -> some View {
        content.nameAlert(gym == nil ? "New Gym" : "Rename Gym", isPresented: $isPresented, name: gym?.name ?? "") { name in
            var saved = gym ?? Gym(name: "")
            saved.name = name
            try model.store.saveGym(saved)
            onSave(saved)
        }
    }
}

private struct NameAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    let title: String
    @Binding var isPresented: Bool
    let original: String
    let save: (String) throws -> Void
    @State private var name = ""
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { if isPresented { name = original } }
            .alert(title, isPresented: $isPresented) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    do {
                        try save(name)
                        model.syncNow()
                    } catch {
                        problem = error.localizedDescription
                    }
                }
            }
            .problemAlert($problem)
    }
}

extension Int {
    /// "1 set", "2 sets"
    func counted(_ noun: String) -> String { "\(self) \(noun)\(self == 1 ? "" : "s")" }
}

extension Date {
    /// "today", "yesterday", "Friday" within the past week, otherwise "14 Dec".
    var dayPhrase: String {
        let calendar = Calendar.current
        return switch calendar.dateComponents([.day], from: calendar.startOfDay(for: self), to: calendar.startOfDay(for: .now)).day ?? 0 {
        case 0: "today"
        case 1: "yesterday"
        case 2...6: formatted(.dateTime.weekday(.wide))
        default: short
        }
    }

    /// "14 Dec", with the year when it isn't this one.
    var short: String {
        let thisYear = Calendar.current.isDate(self, equalTo: .now, toGranularity: .year)
        return formatted(thisYear ? .dateTime.day().month() : .dateTime.day().month().year())
    }
}
