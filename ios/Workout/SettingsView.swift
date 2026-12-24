import SwiftUI
import WorkoutCore

/// Light or dark, kept on this phone only.
enum Theme: String, CaseIterable {
    case automatic, light, dark

    /// Where `@AppStorage` keeps the choice.
    static let key = "theme"

    /// nil follows the iPhone.
    var colorScheme: ColorScheme? {
        switch self {
        case .automatic: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Works without any data too, so you can sign out if the first download fails.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Theme.key) private var theme = Theme.automatic
    @State private var naming = false
    @State private var renaming: Gym?
    @State private var deleting: Gym?
    @State private var confirmSignOut = false

    var body: some View {
        List {
            Section {
                Picker("Theme", selection: $theme) {
                    ForEach(Theme.allCases, id: \.self) { Text($0.rawValue.capitalized) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Theme")
            } footer: {
                Text("Automatic follows your iPhone.")
            }
            if let v = model.store.view { preferences(v) }
            Section("Sync") {
                SyncStatus()
                SyncBadge()
                Button("Sync Now") { Task { await model.store.sync(pull: true) } }.disabled(model.store.status == .syncing)
            }
            Section {
                Button("Sign Out", role: .destructive) { confirmSignOut = true }
                    .confirmationDialog("Sign out of this iPhone?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                        Button("Sign Out", role: .destructive, action: signOut)
                    }
            }
        }
        .navigationTitle("Settings")
        .gymNameAlert(isPresented: $naming, gym: renaming)
        .alert(
            "Delete \(deleting?.name ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
        ) { gym in
            Button("Delete", role: .destructive) { model.perform { try $0.deleteGym(gym) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Workouts and exercises at it are kept, without a gym.") }
    }

    @ViewBuilder private func preferences(_ v: DataView) -> some View {
        let rest = v.data.settings?.restSeconds ?? 120
        Section {
            Stepper(value: Binding(get: { rest }, set: { seconds in model.perform { try $0.setDefaultRest(seconds) } }), in: 0...1800, step: 15) {
                LabeledContent("Default rest", value: rest.asRest)
            }
        } footer: {
            Text("Used unless an exercise has its own rest time.")
        }
        Section {
            ForEach(v.gyms) { gym in
                Button(gym.name) {
                    renaming = gym
                    naming = true
                }
                .foregroundStyle(Color.primary)
                .swipeActions { Button("Delete") { deleting = gym }.tint(.red) }
            }
            Button("Add Gym", systemImage: "plus") {
                renaming = nil
                naming = true
            }
        } header: {
            Text("Gyms")
        } footer: {
            Text("Tap to rename, swipe left to delete.")
        }
    }

    private func signOut() {
        Task {
            do { try await model.signOut() } catch { model.problem = "Not signed out: \(error.localizedDescription)" }
        }
    }
}

/// One line saying whether everything has reached Supabase.
private struct SyncStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.store
        if let error = store.syncError {
            Label("Sync failed: \(error)", systemImage: "exclamationmark.icloud")
        } else if store.status == .offline {
            Label("Offline. Changes are saved on this phone.", systemImage: "icloud.slash")
        } else if store.outbox.isEmpty {
            Label("Up to date", systemImage: "checkmark.icloud")
        } else {
            Label("Changes waiting to sync", systemImage: "arrow.triangle.2.circlepath.icloud")
        }
    }
}
