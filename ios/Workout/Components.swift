import SwiftUI
import WorkoutCore

/// Screens that can be opened from any tab.
enum Route: Hashable {
    case slot(dayId: String, week: Int)
    case freestyle(sessionId: String)
    case day(id: String)
    case exercise(id: String, range: ProgressRange)
    case catalogue(id: String)
    case settings
}

extension View {
    /// Put on the first screen of each tab.
    func routes() -> some View {
        navigationDestination(for: Route.self) { route in
            if route == .settings { SettingsView() } else { WithData { v in
                switch route {
                case .slot(let dayId, let week): PlannedLogger(v: v, dayId: dayId, week: week)
                case .freestyle(let id): FreestyleLogger(v: v, sessionId: id)
                case .day(let id): DayEditor(v: v, dayId: id)
                case .exercise(let id, let range): ExerciseProgress(v: v, exerciseId: id, range: range)
                case .catalogue(let id): if let entry = Catalogue.shared[id] { CatalogueEntryView(v: v, entry: entry) }
                case .settings: EmptyView()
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
}

private struct GymNameAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    let gym: Gym?
    let onSave: (Gym) -> Void
    @State private var name = ""
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { if isPresented { name = gym?.name ?? "" } }
            .alert(gym == nil ? "New Gym" : "Rename Gym", isPresented: $isPresented) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save", action: save)
            }
            .problemAlert($problem)
    }

    private func save() {
        var saved = gym ?? Gym(name: "")
        saved.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !saved.name.isEmpty else { return }
        do {
            try model.store.saveGym(saved)
            onSave(saved)
            model.syncNow()
        } catch {
            problem = error.localizedDescription
        }
    }
}

extension String {
    /// "14 Dec" from an ISO timestamp, with the year when it isn't this one.
    var shortDate: String? {
        guard let date = Timestamp.date(self) else { return nil }
        let thisYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        return date.formatted(thisYear ? .dateTime.day().month() : .dateTime.day().month().year())
    }
}
