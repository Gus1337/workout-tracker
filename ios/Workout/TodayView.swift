import SwiftUI
import WorkoutCore

struct TodayView: View {
    @Environment(AppModel.self) private var model
    let openPlan: () -> Void
    @State private var path: [Route] = []
    @State private var discarding: Session?

    var body: some View {
        NavigationStack(path: $path) {
            WithData { v in
                ScrollView {
                    content(v).padding(.horizontal).padding(.bottom)
                }
                .refreshable { await model.store.sync(pull: true) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    // A button, not a link: the settings also have to open before the first download.
                    Button("Settings", systemImage: model.store.status == .offline ? "icloud.slash" : "gearshape") { path.append(.settings) }
                }
            }
            .routes()
        }
        .alert(
            "Discard this workout?", isPresented: Binding(get: { discarding != nil }, set: { if !$0 { discarding = nil } }), presenting: discarding
        ) { session in
            Button("Discard", role: .destructive) { model.perform { try $0.discardSession(session.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Its logged sets are deleted too.") }
    }

    private func content(_ v: DataView) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SyncBadge()
            let open = v.openFreestyle
            if let open { ResumeCard(v: v, session: open) { discarding = open } }
            if let meso = v.activeMesocycle {
                week(v, meso)
                if open == nil { Button("Freestyle Workout", action: startFreestyle).buttonStyle(SecondaryButtonStyle()) }
                stats(v, meso)
            } else {
                ContentUnavailableView("No Active Mesocycle", systemImage: "calendar").padding(.top, 40)
                if open == nil { Button("Freestyle Workout", action: startFreestyle).buttonStyle(PrimaryButtonStyle()) }
            }
        }
    }

    @ViewBuilder private func week(_ v: DataView, _ meso: Mesocycle) -> some View {
        let week = v.currentWeek(of: meso)
        VStack(alignment: .leading, spacing: 8) {
            Text("Mesocycle \(meso.number) · Week \(week) of \(meso.weeks)").foregroundStyle(.secondary)
            // Tap any day to log it instead of the suggested one.
            HStack(spacing: 8) {
                ForEach(v.days(of: meso.id)) { day in
                    NavigationLink(value: Route.slot(dayId: day.id, week: week)) { DayMark(day: day, state: v.state(of: day, week: week, in: meso)) }
                        .buttonStyle(.plain)
                }
            }
        }
        if let next = v.nextSlot {
            NextCard(v: v, slot: next)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mesocycle complete").foregroundStyle(.secondary)
                    Text("Nice work.").font(.title.bold())
                }
                Button("Plan Mesocycle \(meso.number + 1)", action: openPlan).buttonStyle(PrimaryButtonStyle())
            }
            .card()
        }
    }

    private func stats(_ v: DataView, _ meso: Mesocycle) -> some View {
        let done = v.sessions(in: meso.id, week: v.currentWeek(of: meso))
        return HStack(spacing: 12) {
            // Sessions are planned days only; sets include freestyle workouts counted in this week.
            Stat(value: "\(done.filter { !$0.isFreestyle }.count)/\(v.days(of: meso.id).count)", label: "sessions this week")
            Stat(value: "\(done.reduce(0) { $0 + v.sets(in: $1.id).count })", label: "sets logged")
        }
    }

    private func startFreestyle() {
        var id: String?
        if model.perform({ id = try $0.startFreestyle() }), let id { path.append(.freestyle(sessionId: id)) }
    }
}

/// An unfinished freestyle workout: resume or throw away.
private struct ResumeCard: View {
    let v: DataView
    let session: Session
    let onDiscard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Freestyle in progress").foregroundStyle(.secondary)
                Text([session.startedAt?.shortDate, session.gymId.flatMap { v.gym[$0]?.name }].compactMap(\.self).joined(separator: " · ")).font(.title2.bold())
                Text("^[\(v.entries(of: session.id).count) exercise](inflect: true) · ^[\(v.sets(in: session.id).count) set](inflect: true)").foregroundStyle(.secondary)
            }
            NavigationLink("Resume", value: Route.freestyle(sessionId: session.id)).buttonStyle(PrimaryButtonStyle())
            Button("Discard", role: .destructive, action: onDiscard).frame(maxWidth: .infinity, minHeight: 32)
        }
        .card()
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
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(.rect)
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
            NavigationLink("Start Session", value: Route.slot(dayId: slot.day.id, week: slot.week)).buttonStyle(PrimaryButtonStyle())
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

#if DEBUG
#Preview { RootView().environment(AppModel.demo()) }
#endif
