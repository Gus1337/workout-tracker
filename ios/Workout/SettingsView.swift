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
        CardList {
            Section {
                CardTitle("Theme")
                Picker("Theme", selection: $theme) {
                    ForEach(Theme.allCases, id: \.self) { Text($0.rawValue.capitalized) }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
            } footer: {
                Footnote("Automatic follows your iPhone.")
            }
            if let v = model.store.view { preferences(v) }
            Section { SyncStatus() }
            Section {
                Button("Sign Out", role: .destructive) { confirmSignOut = true }
                    .buttonStyle(SecondaryButtonStyle())
                    .bareRow()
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
                ValueRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Default rest").fontWeight(.medium).foregroundStyle(.textPrimary)
                        Text("Between sets").font(.footnote).foregroundStyle(.textSecondary)
                    }
                } value: {
                    Text(rest.asRest).fontWeight(.semibold).monospacedDigit().foregroundStyle(.textPrimary)
                }
            }
        } footer: {
            Footnote("Used unless an exercise has its own rest time.")
        }
        Section {
            CardTitle("Gyms")
            ForEach(v.gyms) { gym in
                Button {
                    renaming = gym
                    naming = true
                } label: {
                    HStack {
                        Text(gym.name).fontWeight(.medium).foregroundStyle(.textPrimary).frame(maxWidth: .infinity, alignment: .leading)
                        Chevron()
                    }
                }
                .accessibilityHint("Renames it")
                .swipeActions { Button("Delete") { deleting = gym }.tint(.red) }
            }
            Button("Add Gym", systemImage: "plus") {
                renaming = nil
                naming = true
            }
        } footer: {
            Footnote("Tap to rename, swipe left to delete.")
        }
    }

    private func signOut() {
        Task {
            do { try await model.signOut() } catch { model.problem = "Not signed out: \(error.localizedDescription)" }
        }
    }
}

/// Whether everything has reached Supabase, and a button to sync again.
private struct SyncStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let status = status
        VStack(alignment: .leading, spacing: 0) {
            ValueRow {
                HStack(spacing: 12) {
                    Image(systemName: status.icon).font(.title3).foregroundStyle(status.color).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(status.title).fontWeight(.medium).foregroundStyle(.textPrimary)
                        Text(status.detail).font(.footnote).foregroundStyle(.textSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
            } value: {
                Button("Sync Now") { Task { await model.store.sync(pull: true) } }
                    .buttonStyle(CapsuleButtonStyle(color: .onAccentSoft, fill: .accentSoft))
                    .fixedSize()
                    .disabled(model.store.status == .syncing)
            }
            SyncBadge().buttonStyle(.borderless) // or a tap anywhere in the row would press it
        }
        .padding(.vertical, 4)
    }

    private var status: (icon: String, color: Color, title: String, detail: String) {
        let store = model.store
        return if let error = store.syncError {
            ("exclamationmark.icloud", .destructive, "Sync failed", error)
        } else if store.status == .offline {
            ("icloud.slash", .textSecondary, "Offline", "Changes are saved on this phone.")
        } else if store.outbox.isEmpty {
            ("checkmark.icloud", .progress, "Up to date", "Everything is synced.")
        } else {
            ("arrow.triangle.2.circlepath.icloud", .textSecondary, "Changes waiting to sync", "They are saved on this phone.")
        }
    }
}
