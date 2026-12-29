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
        return VStack(alignment: .leading, spacing: 12) {
            SyncBadge()
            WeekCard(v: v, week: v.weekOverview(at: now), openPlan: openPlan) { open in
                if let open {
                    Button(role: .destructive) { discarding = open } label: { Text("Discard Workout").frame(minHeight: 44).contentShape(.rect) }
                        .foregroundStyle(.destructive)
                } else {
                    otherWorkout(v)
                }
            }
            topMover(v, now)
            WeightCard()
        }
    }

    private func otherWorkout(_ v: DataView) -> some View {
        Menu {
            ForEach(v.routines) { routine in Button(routine.name) { path.append(.start(routineId: routine.id)) } }
            Divider()
            Button("Freestyle", systemImage: "plus", action: startFreestyle)
        } label: {
            Label("Choose a Different Workout", systemImage: "arrow.left.arrow.right").frame(minHeight: 44).contentShape(.rect)
        }
        .menuOrder(.fixed)
        .foregroundStyle(.textSecondary)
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

/// Monday to Sunday, and what there is to do or see on the chosen day.
private struct WeekCard<Footer: View>: View {
    let v: DataView
    let week: WeekOverview
    let openPlan: () -> Void
    /// Given the workout in progress, if any.
    @ViewBuilder let footer: (Session?) -> Footer
    /// nil: today.
    @State private var chosen: Date?

    var body: some View {
        let today = week.days.first(where: \.plan.isToday)
        let shown = week.days.first { $0.id == chosen } ?? today
        VStack(spacing: 12) {
            ViewThatFits {
                HStack { title; Spacer(); count }
                VStack(alignment: .leading) { title; count }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 0) {
                ForEach(week.days) { day in
                    let label = DayLabel(day: day, letter: Weekday.letter(v.weekday(day.id)), isShown: day.id == shown?.id)
                    if day.items.isEmpty {
                        label
                    } else {
                        Button { chosen = day.id } label: { label.contentShape(.rect) }.buttonStyle(.plain)
                            .accessibilityAddTraits(day.id == shown?.id ? .isSelected : [])
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge) // seven columns have no room for more
            if let shown {
                VStack(spacing: 8) {
                    ForEach(Array(shown.items.enumerated()), id: \.offset) { i, item in
                        row(item, on: shown.plan, isLast: i == shown.items.count - 1)
                    }
                }
            }
            footer(week.open)
        }
        .card()
        .onChange(of: today?.id) { chosen = nil } // a new day starts on today again
    }

    private var title: some View { Text("This week").fontWeight(.semibold).foregroundStyle(.textPrimary) }

    private var count: some View {
        let progress = week.progress
        let text = progress.planned == 0 ? (progress.done + progress.extra).counted("workout")
            : progress.left > 0 ? "\(progress.left) of \(progress.planned) left" : "All \(progress.planned) done"
        return Text(text + (progress.planned > 0 && progress.extra > 0 ? ", +\(progress.extra) extra" : "")).foregroundStyle(.textSecondary)
    }

    @ViewBuilder private func row(_ item: DayItem, on day: ScheduledDay, isLast: Bool) -> some View {
        let name = day.isToday ? "Today" : day.date.formatted(.dateTime.weekday(.wide))
        let next = day.isToday && isLast ? week.next.map(nextText) : nil
        switch item {
        case .done(let session):
            let date = v.date[session.id]
            let elsewhere = date.flatMap { v.calendar.isDate($0, inSameDayAs: day.date) ? nil : " " + $0.formatted(.dateTime.weekday(.wide)) }
            DayRow(icon: "checkmark", color: .progress, fill: .progressSoft, caption: "\(name) · Done\(elsewhere ?? "")", title: v.name(of: session),
                   detail: next ?? v.sets(in: session.id).count.counted("set")) {
                NavigationLink("Open", value: Route.workout(sessionId: session.id)).buttonStyle(CapsuleButtonStyle(color: .textPrimary, fill: .cardBackground))
                    .accessibilityLabel("Open \(v.name(of: session))")
            }
        case .resume(let session):
            let date = v.date[session.id].flatMap { v.calendar.isDate($0, inSameDayAs: day.date) ? nil : $0.short }
            DayRow(icon: "dumbbell.fill", color: .onAccent, fill: .accentColor, caption: "In progress", title: v.name(of: session),
                   detail: [date, v.sets(in: session.id).count.counted("set") + " logged"].compactMap(\.self).joined(separator: " · ")) {
                NavigationLink("Resume", value: Route.workout(sessionId: session.id)).buttonStyle(CapsuleButtonStyle())
            }
        case .start(let routine):
            // Only one thing on the card is the thing to do now.
            let isNow = day.isToday && week.open == nil
            DayRow(icon: "dumbbell.fill", color: isNow ? .onAccent : .onAccentSoft, fill: isNow ? .accentColor : .accentSoft,
                   caption: day.isMissed ? "\(name) · Missed" : day.isToday && v.scheduleMode == .rotation ? "Up next" : name,
                   title: routine.name, detail: muscles(of: routine)) {
                if week.canStart {
                    NavigationLink("Start", value: Route.start(routineId: routine.id))
                        .buttonStyle(isNow ? CapsuleButtonStyle() : CapsuleButtonStyle(color: .textPrimary, fill: .cardBackground))
                        .accessibilityLabel("Start \(routine.name)")
                }
            }
        case .rest:
            DayRow(icon: "moon.fill", color: .textSecondary, fill: .control, caption: name, title: "Rest day", detail: next) {}
        case .nothing:
            DayRow(icon: "calendar", color: .textSecondary, fill: .control, caption: name, title: "Nothing scheduled",
                   detail: v.routines.isEmpty ? "Make your first routine under Plan, or start a freestyle workout." : "Choose which routine to do when, under Plan.") {}
            Button("Open Plan", action: openPlan).buttonStyle(PrimaryButtonStyle())
        }
    }

    private func nextText(_ next: UpNext.Workout) -> String {
        "Next: \(next.routine.name)" + (next.date.map { " on \($0.formatted(.dateTime.weekday(.wide)))" } ?? "")
    }

    /// "Chest, back, shoulders"
    private func muscles(of routine: Routine) -> String {
        let muscles = v.muscles(of: routine.id)
        return muscles.isEmpty ? "No exercises yet" : muscles.enumerated().map { $0 == 0 ? $1 : $1.lowercased() }.joined(separator: ", ")
    }
}

/// A day in the week: its date, and below it a check when done, a dot when planned or a ring when missed.
/// A day with another workout than the planned one has two marks.
private struct DayLabel: View {
    let day: WeekOverview.Day
    let letter: String
    let isShown: Bool

    var body: some View {
        let plan = day.plan
        VStack(spacing: 4) {
            Text(letter).font(.footnote.weight(plan.isToday ? .bold : .regular)).foregroundStyle(plan.isToday ? Color.accentColor : .textSecondary)
            Text("\(Calendar.trainingWeek.component(.day, from: plan.date))")
                .font(.callout.weight(plan.isToday || isShown ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(plan.isToday ? (isShown ? .onAccent : .accentColor) : day.items.isEmpty ? .textSecondary : .textPrimary)
                .frame(width: 36, height: 36)
                .background { if isShown { Circle().fill(plan.isToday ? Color.accentColor : .control) } }
            HStack(spacing: 4) { marks }.frame(height: 12)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(plan.date.formatted(.dateTime.weekday(.wide).day().month()))
        .accessibilityValue((plan.isToday ? "today, " : "") + status)
    }

    private var status: String {
        var parts: [String] = []
        if day.plan.trained, day.plan.doneBy == nil { parts.append("workout done") }
        if let routine = day.plan.routine { parts.append("\(routine.name) \(day.plan.doneBy != nil ? "done" : day.plan.isMissed ? "missed" : "planned")") }
        return parts.isEmpty ? "nothing planned" : parts.joined(separator: ", ")
    }

    @ViewBuilder private var marks: some View {
        if day.isDone {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.progress)
        }
        if day.plan.isMissed {
            Circle().strokeBorder(.textSecondary, lineWidth: 1.5).frame(width: 8, height: 8)
        } else if day.plan.routine != nil, day.plan.doneBy == nil {
            Circle().fill(.textSecondary).frame(width: 6, height: 6)
        }
    }
}

/// One thing on the chosen day, with a button when there is something to do.
private struct DayRow<Action: View>: View {
    let icon: String
    let color: Color
    let fill: Color
    let caption: String
    let title: String
    let detail: String?
    @ViewBuilder let action: Action

    var body: some View {
        ValueRow {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(color)
                    .frame(width: 40, height: 40).background(fill, in: .rect(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(caption).font(.subheadline).foregroundStyle(.textSecondary)
                    Text(title).font(.headline).foregroundStyle(.textPrimary)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(.textSecondary) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        } value: {
            action.fixedSize()
        }
        .padding(12)
        .background(.screenBackground, in: .rect(cornerRadius: 18))
    }
}

#if DEBUG
#Preview { RootView().environment(AppModel.demo()) }
#endif
