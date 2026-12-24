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
        let now = Date.now
        let open = v.openWorkout(at: now)
        let upNext = v.upNext(at: now)
        return VStack(alignment: .leading, spacing: 16) {
            SyncBadge()
            if let open { ResumeCard(v: v, session: open) { discarding = open } }
            WeekStrip(days: v.days(inWeekOf: now), next: open == nil ? upNext : nil)
            // While a routine's workout is open, what comes after it can wait.
            if open?.isFreestyle ?? true { UpNextCard(v: v, upNext: upNext, openPlan: openPlan) }
            if open == nil {
                missed(v, now)
                otherWorkout(v)
            }
            stats(v, now)
            WeightCard()
        }
    }

    /// Days of this week that were missed: they can still be done.
    @ViewBuilder private func missed(_ v: DataView, _ now: Date) -> some View {
        let days = v.days(inWeekOf: now).filter(\.isMissed)
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Missed this week").foregroundStyle(.secondary)
                ForEach(days) { day in
                    if let routine = day.routine {
                        NavigationLink(value: Route.start(routineId: routine.id)) {
                            HStack {
                                Text(routine.name)
                                Spacer()
                                Text(day.date.formatted(.dateTime.weekday(.wide))).foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                            }
                            .frame(minHeight: 44).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .card()
        }
    }

    private func otherWorkout(_ v: DataView) -> some View {
        Menu("Other Workout") {
            ForEach(v.routines) { routine in Button(routine.name) { path.append(.start(routineId: routine.id)) } }
            Divider()
            Button("Freestyle", systemImage: "plus", action: startFreestyle)
        }
        .menuOrder(.fixed)
        .buttonStyle(SecondaryButtonStyle())
    }

    private func stats(_ v: DataView, _ now: Date) -> some View {
        let progress = v.progress(inWeekOf: now)
        let sets = v.trained(inWeekOf: now).reduce(0) { $0 + v.sets(in: $1.id).count }
        let count = progress.planned == 0 ? "\(progress.done + progress.extra)" : "\(progress.done)/\(progress.planned)"
        return HStack(spacing: 12) {
            Stat(value: count, label: "workouts this week" + (progress.planned > 0 && progress.extra > 0 ? ", +\(progress.extra) extra" : ""))
            Stat(value: "\(sets)", label: "sets logged")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func startFreestyle() {
        var id: String?
        if model.perform({ id = try $0.startFreestyle() }), let id { path.append(.workout(sessionId: id)) }
    }
}

/// An unfinished workout: resume or throw away.
private struct ResumeCard: View {
    let v: DataView
    let session: Session
    let onDiscard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("In progress").foregroundStyle(.secondary)
                Text(v.name(of: session)).font(.title.bold())
                Text([v.date[session.id]?.short, session.gymId.flatMap { v.gym[$0]?.name }, v.sets(in: session.id).count.counted("set") + " logged"]
                    .compactMap(\.self).joined(separator: " · ")).foregroundStyle(.secondary)
            }
            NavigationLink("Resume", value: Route.workout(sessionId: session.id)).buttonStyle(PrimaryButtonStyle())
            Button("Discard", role: .destructive, action: onDiscard).frame(maxWidth: .infinity, minHeight: 32)
        }
        .card()
    }
}

/// Monday to Sunday: what was trained, what is planned and what was missed.
private struct WeekStrip: View {
    let days: [ScheduledDay]
    let next: UpNext?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(days.enumerated()), id: \.element.id) { i, day in
                let done = day.doneBy != nil || day.trained
                VStack(spacing: 6) {
                    Text(Weekday.letter(i + 1)).font(.footnote.weight(day.isToday ? .bold : .regular)).foregroundStyle(day.isToday ? .primary : .secondary)
                    ZStack {
                        if done {
                            Circle().fill(.tint)
                            Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(Color(.systemBackground))
                        } else if day.isMissed {
                            Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [3]))
                        } else if day.routine != nil || (day.isToday && isTraining) {
                            Circle().strokeBorder(day.isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary), lineWidth: day.isToday ? 2 : 1)
                        } else {
                            Circle().fill(.quaternary).frame(width: 6, height: 6)
                        }
                    }
                    .frame(width: 30, height: 30)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Weekday.full(i + 1))
                .accessibilityValue([day.isToday ? "today" : nil, day.routine?.name, done ? "done" : day.isMissed ? "missed" : day.routine == nil ? "nothing planned" : "planned"]
                    .compactMap(\.self).joined(separator: ", "))
            }
        }
    }

    private var isTraining: Bool { if case .train = next { true } else { false } }
}

/// What the schedule says about today.
private struct UpNextCard: View {
    let v: DataView
    let upNext: UpNext
    let openPlan: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch upNext {
            case .train(let routine): workout(routine)
            case .rest(let then): message("Today", "Rest day", then)
            case .trained(let then): message("Today", "Done for today", then)
            case .nothing:
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing scheduled").font(.title2.bold())
                    Text(v.routines.isEmpty ? "Make your first routine under Plan, or start a freestyle workout." : "Choose which routine to do when, under Plan.")
                        .foregroundStyle(.secondary)
                }
                Button("Open Plan", action: openPlan).buttonStyle(PrimaryButtonStyle())
            }
        }
        .card()
    }

    @ViewBuilder private func workout(_ routine: Routine) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v.scheduleMode == .week ? "Today" : "Up next").foregroundStyle(.secondary)
            Text(routine.name).font(.title.bold())
        }
        ForEach(v.exercises(of: routine.id)) { item in
            HStack(alignment: .firstTextBaseline) {
                Text(v.exercise[item.exerciseId]?.label ?? "?").lineLimit(1)
                Spacer(minLength: 16)
                Text(v.lastSets(item.exerciseId).top?.short ?? "new").monospacedDigit().foregroundStyle(.secondary).fixedSize()
            }
            .accessibilityElement(children: .combine)
        }
        NavigationLink("Start Workout", value: Route.start(routineId: routine.id)).buttonStyle(PrimaryButtonStyle())
    }

    private func message(_ caption: String, _ title: String, _ then: UpNext.Workout?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption).foregroundStyle(.secondary)
            Text(title).font(.title.bold())
            if let then {
                Text("Next: \(then.routine.name)" + (then.date.map { " on \($0.formatted(.dateTime.weekday(.wide)))" } ?? "")).foregroundStyle(.secondary)
            }
        }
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
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview { RootView().environment(AppModel.demo()) }
#endif
