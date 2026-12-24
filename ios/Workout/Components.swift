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
        padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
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
                Button("Try Again") { Task { await model.store.sync(pull: true) } }
            }
        } else {
            ProgressView("Downloading your plan…").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Filled, full-width button. The system one puts white text on the accent colour, which is too
/// light for that in dark mode.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .lineLimit(1)
            .foregroundStyle(Color(.systemBackground))
            .padding(.horizontal)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(.tint, in: .rect(cornerRadius: 18))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(.tint)
            .padding(.horizontal)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.6 : 1)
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
                    Label("\(refused.count) not accepted by the server", systemImage: "exclamationmark.icloud")
                }
                .tint(.red)
            } else if waiting > 0 {
                Button { model.syncNow() } label: {
                    Label("^[\(waiting) change](inflect: true) saved on phone", systemImage: "iphone")
                }
                .tint(.secondary)
            }
        }
        .font(.footnote)
        .alert("Not Accepted by the Server", isPresented: $showRefused) {
            Button("Try Again") { model.syncNow() }
            Button("Discard Changes", role: .destructive) { model.perform { try $0.discardRejected() } }
            Button("Close", role: .cancel) {}
        } message: {
            Text(Set(refused.compactMap(\.error)).sorted().joined(separator: "\n"))
        }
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
            Picker("Gym", selection: Binding(get: { current?.id }, set: { onPick($0) })) {
                Text(noneLabel).tag(String?.none)
                ForEach(v.gyms) { Text($0.name).tag(Optional($0.id)) }
            }
            Button("New Gym…", systemImage: "plus") { adding = true }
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
    /// "14 Dec", with the year when it isn't this one.
    var short: String {
        let thisYear = Calendar.current.isDate(self, equalTo: .now, toGranularity: .year)
        return formatted(thisYear ? .dateTime.day().month() : .dateTime.day().month().year())
    }
}
