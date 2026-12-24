import SwiftUI
import WorkoutCore

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Group {
                if let view = model.store.view {
                    ScrollView {
                        content(view).padding(.horizontal).padding(.bottom)
                    }
                    .refreshable { await model.store.sync(pull: true) }
                } else if model.store.status == .offline {
                    ContentUnavailableView {
                        Label("No Data Yet", systemImage: "wifi.slash")
                    } description: {
                        Text(model.store.syncError ?? "Connect to the internet once to download your plan.")
                    } actions: {
                        Button("Try Again") { Task { await model.store.sync(pull: true) } }
                    }
                } else {
                    ProgressView("Downloading your plan…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        SyncStatus()
                        Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive, action: signOut)
                    } label: {
                        Label("Account", systemImage: model.store.status == .offline ? "icloud.slash" : "person.crop.circle")
                    }
                }
            }
            .alert("Something Went Wrong", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: {
                Text(problem ?? "")
            }
            .onAppear { problem = model.store.loadError }
        }
    }

    private func signOut() {
        Task {
            do { try await model.signOut() } catch { problem = "Not signed out: \(error.localizedDescription)" }
        }
    }

    @ViewBuilder private func content(_ v: DataView) -> some View {
        if let meso = v.activeMesocycle {
            let week = v.currentWeek(of: meso)
            let days = v.days(of: meso.id)
            let done = v.sessions(in: meso.id, week: week)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Mesocycle \(meso.number) · Week \(week) of \(meso.weeks)").foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        ForEach(days) { DayMark(day: $0, state: v.state(of: $0, week: week, in: meso)) }
                    }
                }
                if let next = v.nextSlot {
                    NextCard(v: v, slot: next)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Mesocycle complete").foregroundStyle(.secondary)
                        Text("Nice work.").font(.title2.bold())
                    }
                    .card()
                }
                HStack(spacing: 12) {
                    // Sessions are planned days only; sets include freestyle workouts counted in this week.
                    Stat(value: "\(done.filter { !$0.isFreestyle }.count)/\(days.count)", label: "sessions this week")
                    Stat(value: "\(done.reduce(0) { $0 + v.sets(in: $1.id).count })", label: "sets logged")
                }
            }
        } else {
            ContentUnavailableView("No Active Mesocycle", systemImage: "calendar", description: Text("Start one in the web app."))
                .padding(.top, 80)
        }
    }
}

private struct DayMark: View {
    let day: WorkoutDay
    let state: SlotState

    var body: some View {
        VStack(spacing: 6) {
            Capsule()
                .fill(state == .done ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                .overlay { if state == .next { Capsule().strokeBorder(.tint, lineWidth: 1.5) } }
                .frame(height: 8)
            Text(day.name)
                .font(.footnote.weight(state == .next ? .semibold : .regular))
                .foregroundStyle(state == .next ? .primary : .secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Day \(day.position), \(day.name)")
        .accessibilityValue(String(describing: state))
    }
}

private struct NextCard: View {
    let v: DataView
    let slot: Slot

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Up next").foregroundStyle(.secondary)
                Text("Day \(slot.day.position) · \(slot.day.name)").font(.title.bold())
            }
            ForEach(v.plan(of: slot.day.id)) { item in
                let top = v.lastSets(item.exerciseId).top
                HStack(alignment: .firstTextBaseline) {
                    Text(v.exercise[item.exerciseId]?.label ?? "?").lineLimit(1)
                    Spacer(minLength: 16)
                    Text(top.map { "\(Format.kg($0.weightKg)) × \($0.reps)" } ?? "new")
                        .monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}

private struct Stat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title.weight(.semibold).monospacedDigit())
            Text(label).font(.subheadline).foregroundStyle(.secondary)
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// One line saying whether everything has reached Supabase.
private struct SyncStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.store
        let waiting = store.outbox.count
        if let error = store.syncError {
            Label("Sync failed: \(error)", systemImage: "exclamationmark.icloud")
        } else if waiting > 0 {
            Label("\(waiting) saved on phone", systemImage: "iphone")
        } else if store.status == .offline {
            Label("Offline", systemImage: "icloud.slash")
        } else {
            Label("Up to date", systemImage: "checkmark.icloud")
        }
    }
}

extension View {
    fileprivate func card() -> some View {
        padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
    }
}

#if DEBUG
#Preview { RootView().environment(AppModel.demo()) }
#endif
