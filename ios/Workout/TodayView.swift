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
            .background(.screenBackground)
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
        return VStack(alignment: .leading, spacing: 12) {
            SyncBadge()
            if let open { ResumeCard(v: v, session: open) { discarding = open } }
            WeekCard(days: v.days(inWeekOf: now), progress: v.progress(inWeekOf: now))
            // While a routine's workout is open, what comes after it can wait.
            if open?.isFreestyle ?? true {
                UpNextCard(v: v, upNext: upNext, openPlan: openPlan) { if open == nil { otherWorkout(v) } }
            }
            if open == nil { missed(v, now) }
            topMover(v, now)
            WeightCard()
        }
    }

    /// Days of this week that were missed: they can still be done.
    @ViewBuilder private func missed(_ v: DataView, _ now: Date) -> some View {
        let days = v.days(inWeekOf: now).filter(\.isMissed)
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Missed this week").foregroundStyle(.textSecondary)
                ForEach(days) { day in
                    if let routine = day.routine {
                        NavigationLink(value: Route.start(routineId: routine.id)) {
                            HStack {
                                Text(routine.name).fontWeight(.medium).foregroundStyle(.textPrimary)
                                Spacer()
                                Text(day.date.formatted(.dateTime.weekday(.wide))).foregroundStyle(.textSecondary)
                                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.textSecondary)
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
        Menu("Other") {
            ForEach(v.routines) { routine in Button(routine.name) { path.append(.start(routineId: routine.id)) } }
            Divider()
            Button("Freestyle", systemImage: "plus", action: startFreestyle)
        }
        .menuOrder(.fixed)
        .buttonStyle(SecondaryButtonStyle(fill: .control))
        .accessibilityLabel("Other Workout")
    }

    /// The lift that gained the most so far.
    @ViewBuilder private func topMover(_ v: DataView, _ now: Date) -> some View {
        if let mover = v.topMover(v.statsExercises(over: .allTime, at: now), over: .allTime, at: now) {
            NavigationLink(value: Route.exercise(id: mover.exercise.id, range: .allTime)) {
                ValueRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Top mover, all-time").font(.subheadline).foregroundStyle(.textSecondary)
                        Text(mover.exercise.label).fontWeight(.semibold).foregroundStyle(.textPrimary)
                    }
                    .multilineTextAlignment(.leading)
                } value: {
                    ProgressTag(change: .weight(mover.delta))
                }
                .card()
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
        }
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
                Text("In progress").foregroundStyle(.textSecondary)
                Text(v.name(of: session)).font(.title.bold()).foregroundStyle(.textPrimary)
                Text([v.date[session.id]?.short, session.gymId.flatMap { v.gym[$0]?.name }, v.sets(in: session.id).count.counted("set") + " logged"]
                    .compactMap(\.self).joined(separator: " · ")).foregroundStyle(.textSecondary)
            }
            NavigationLink("Resume", value: Route.workout(sessionId: session.id)).buttonStyle(PrimaryButtonStyle())
            Button("Discard", role: .destructive, action: onDiscard).foregroundStyle(.destructive).frame(maxWidth: .infinity, minHeight: 44)
        }
        .card()
    }
}

/// How many workouts this week, and Monday to Sunday: what was trained, what is planned and what was missed.
private struct WeekCard: View {
    let days: [ScheduledDay]
    let progress: WeekProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits {
                HStack { count; Spacer(); caption }
                VStack(alignment: .leading) { count; caption }
            }
            HStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.element.id) { i, day in self.day(day, weekday: i + 1) }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge) // seven columns have no room for more
        }
        .card()
    }

    private var count: some View {
        let total = progress.done + progress.extra
        let text = progress.planned == 0 ? total.counted("workout")
            : "\(progress.done) of \(progress.planned.counted("workout"))" + (progress.extra > 0 ? ", +\(progress.extra) extra" : "")
        return Text(text).fontWeight(.semibold).foregroundStyle(.textPrimary)
    }

    private var caption: some View { Text("This week").foregroundStyle(.textSecondary) }

    private func day(_ day: ScheduledDay, weekday: Int) -> some View {
        let done = day.doneBy != nil || day.trained
        return VStack(spacing: 6) {
            Text(Weekday.letter(weekday)).font(.footnote.weight(day.isToday ? .bold : .regular)).foregroundStyle(day.isToday ? Color.accentColor : .textSecondary)
            Text("\(Calendar.trainingWeek.component(.day, from: day.date))")
                .font(.callout.weight(day.isToday || done ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(day.isToday ? .onAccent : done ? .progress : .textSecondary)
                .frame(width: 34, height: 34)
                .background {
                    if day.isToday {
                        Circle().fill(.tint)
                    } else if done {
                        Circle().fill(.progressSoft)
                    } else if day.isMissed {
                        Circle().strokeBorder(.textSecondary, style: StrokeStyle(lineWidth: 1, dash: [3]))
                    } else if day.routine != nil {
                        Circle().strokeBorder(.track, lineWidth: 1.5)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if done {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption.bold())
                            .symbolRenderingMode(.palette).foregroundStyle(.cardBackground, .progress)
                            .background(.cardBackground, in: .circle)
                            .offset(x: 4, y: 3)
                    }
                }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).day().month()))
        .accessibilityValue([day.isToday ? "today" : nil, day.routine?.name, done ? "done" : day.isMissed ? "missed" : day.routine == nil ? "nothing planned" : "planned"]
            .compactMap(\.self).joined(separator: ", "))
    }
}

/// What the schedule says about today.
private struct UpNextCard<Other: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let v: DataView
    let upNext: UpNext
    let openPlan: () -> Void
    /// Starts something else than what is up next.
    @ViewBuilder let other: Other

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch upNext {
            case .train(let routine): workout(routine)
            case .rest(let then):
                message("Today", "Rest day", then)
                other
            case .trained(let then):
                message("Today", "Done for today", then)
                other
            case .nothing:
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing scheduled").font(.title2.bold()).foregroundStyle(.textPrimary)
                    Text(v.routines.isEmpty ? "Make your first routine under Plan, or start a freestyle workout." : "Choose which routine to do when, under Plan.")
                        .foregroundStyle(.textSecondary)
                }
                actions { Button("Open Plan", action: openPlan) }
            }
        }
        .card()
    }

    @ViewBuilder private func workout(_ routine: Routine) -> some View {
        let items = v.exercises(of: routine.id).map { (id: $0.id, name: v.exercise[$0.exerciseId]?.label ?? "?", top: v.lastSets($0.exerciseId).top) }
        ValueRow(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(v.scheduleMode == .week ? "Today" : "Up next").foregroundStyle(.textSecondary)
                Text(routine.name).font(.title.bold()).foregroundStyle(.textPrimary)
            }
        } value: {
            if items.contains(where: { $0.top != nil }) {
                Text("Last time").font(.subheadline).foregroundStyle(.textSecondary).accessibilityHidden(true)
            }
        }
        ForEach(items, id: \.id) { item in
            ValueRow {
                Text(item.name).fontWeight(.medium).foregroundStyle(.textPrimary).fixedSize(horizontal: false, vertical: true)
            } value: {
                if let top = item.top {
                    Text(top.short).fontWeight(.medium).monospacedDigit().foregroundStyle(.textPrimary).fixedSize()
                        .accessibilityLabel("last time \(top.short)")
                } else {
                    Tag(text: "New", color: .onAccentSoft, fill: .accentSoft)
                }
            }
            .accessibilityElement(children: .combine)
        }
        actions { NavigationLink("Start Workout", value: Route.start(routineId: routine.id)) }
    }

    /// The main button with "Other" next to it, or below it when the text is large.
    private func actions(@ViewBuilder main: () -> some View) -> some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            main().buttonStyle(PrimaryButtonStyle())
            other.fixedSize(horizontal: !isLarge, vertical: false)
        }
    }

    private func message(_ caption: String, _ title: String, _ then: UpNext.Workout?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption).foregroundStyle(.textSecondary)
            Text(title).font(.title.bold()).foregroundStyle(.textPrimary)
            if let then {
                Text("Next: \(then.routine.name)" + (then.date.map { " on \($0.formatted(.dateTime.weekday(.wide)))" } ?? "")).foregroundStyle(.textSecondary)
            }
        }
    }
}

#if DEBUG
#Preview { RootView().environment(AppModel.demo()) }
#endif
