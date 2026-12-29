import Charts
import SwiftUI
import WorkoutCore

struct StatsView: View {
    var body: some View {
        NavigationStack {
            WithData { Stats(v: $0) }
                .navigationTitle("Stats")
                .routes()
        }
    }
}

private struct Stats: View {
    private enum Page { case overview, muscles, lifts }
    let v: DataView
    @State private var page = Page.overview
    @State private var range = ProgressRange.recent

    var body: some View {
        CardList {
            Picker("Show", selection: $page) {
                Text("Overview").tag(Page.overview)
                Text("Muscles").tag(Page.muscles)
                Text("Lifts").tag(Page.lifts)
            }
            .segmentedRow()
            switch page {
            case .overview: StatsOverview(v: v)
            case .muscles: Muscles(v: v)
            case .lifts: Lifts(v: v, range: $range)
            }
        }
    }
}

private struct Muscles: View {
    let v: DataView

    var body: some View {
        let week = v.muscleWeek(of: .now)
        if week.toTrain.isEmpty && week.done.isEmpty {
            Section { ContentUnavailableView("No Sets This Week", systemImage: "figure.strengthtraining.traditional", description: Text("Nothing planned or logged this week.")).emptyState() }
        } else {
            Section {
                ValueRow(alignment: .firstTextBaseline) { total(week) } value: { Text("This week").font(.subheadline).foregroundStyle(.textSecondary) }
                    .accessibilityElement(children: .combine)
            }
            if !week.toTrain.isEmpty {
                Section {
                    CardTitle("Still to train")
                    ToTrain(volumes: week.toTrain).padding(.vertical, 4)
                }
            }
            Section {
                if !week.done.isEmpty {
                    CardTitle("Done")
                    ForEach(week.done, id: \.muscle) { done($0).listRowSeparator(.hidden) }
                }
            } footer: {
                Footnote("Logged since Monday, of what your schedule adds up to. A secondary muscle counts half a set.")
            }
        }
    }

    /// "42.5 of 81 sets", or just the sets when nothing is planned.
    private func total(_ week: MuscleWeek) -> some View {
        let logged = week.planned == 0 ? week.done.reduce(0) { $0 + $1.logged } : week.logged
        let rest = week.planned == 0 ? (logged == 1 ? " set" : " sets") : " of \(week.planned.sets) sets"
        return Text("\(Text(logged.sets).bold())\(Text(rest).foregroundStyle(.textSecondary))")
            .font(.title.monospacedDigit()).foregroundStyle(.textPrimary)
    }

    private func done(_ volume: MuscleVolume) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.progress)
                .frame(width: 28, height: 28).background(.progressSoft, in: .circle)
                .accessibilityHidden(true)
            ValueRow {
                Text(volume.muscle).fontWeight(.medium).foregroundStyle(.textPrimary)
            } value: {
                Text(volume.planned > 0 ? "\(volume.logged.sets) of \(volume.planned.sets) sets" : "\(volume.logged.sets) \(volume.logged == 1 ? "set" : "sets")")
                    .monospacedDigit().foregroundStyle(.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A bar per muscle, lined up in columns. One row of the List, because rows can't share columns.
private struct ToTrain: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let volumes: [MuscleVolume]

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(volumes, id: \.muscle) { volume in
                    VStack(alignment: .leading, spacing: 6) { name(volume); left(volume); bar(volume) }
                }
            }
        } else {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 18) {
                ForEach(volumes, id: \.muscle) { volume in
                    GridRow { name(volume); bar(volume); left(volume).gridColumnAlignment(.trailing) }
                }
            }
        }
    }

    private func name(_ volume: MuscleVolume) -> some View { Text(volume.muscle).fontWeight(.medium).foregroundStyle(.textPrimary).fixedSize().accessibilityHidden(true) }

    private func left(_ volume: MuscleVolume) -> some View {
        Text("\(volume.left.sets) left").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.textPrimary).fixedSize()
            .accessibilityLabel("\(volume.muscle), \(volume.left.sets) of \(volume.planned.sets) sets left")
    }

    private func bar(_ volume: MuscleVolume) -> some View {
        Capsule().fill(.control).frame(height: 10)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    // Never narrower than it is high, so a little still shows as a dot.
                    if volume.logged > 0 { Capsule().fill(.tint).frame(width: max(g.size.height, g.size.width * volume.logged / volume.planned)) }
                }
            }
            .accessibilityHidden(true)
    }
}

extension Double {
    /// Sets, which can be halves: "9" or "3.5"
    fileprivate var sets: String { formatted(.number.precision(.fractionLength(0...1))) }
}

private struct Lifts: View {
    let v: DataView
    @Binding var range: ProgressRange

    var body: some View {
        let now = Date.now
        let lifts = v.lifts(over: range, at: now)
        Section { RangePicker(range: $range).segmentedRow() }
        if let mover = v.topMover(lifts.map(\.exercise), over: range, at: now), let lift = lifts.first(where: { $0.id == mover.exercise.id }) {
            Section {
                NavigationLink(value: Route.exercise(id: lift.id, range: range)) { TopMover(lift: lift, range: range) }
                    .navigationLinkIndicatorVisibility(.hidden) // dark on navy
                    .listRowBackground(Color.heroNavy)
            }
        }
        Section {
            // 12 weeks: latest top set. All time: best set ever. Both with the change over the range.
            ForEach(lifts) { lift in
                NavigationLink(value: Route.exercise(id: lift.id, range: range)) {
                    ValueRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lift.exercise.label).fontWeight(.medium).foregroundStyle(.textPrimary)
                            Text(lift.exercise.primaryMuscle).font(.footnote).foregroundStyle(.textSecondary)
                        }
                    } value: {
                        let top = range == .allTime ? lift.tops.allTimeBest?.top : lift.tops.last?.top
                        let change = lift.tops.change
                        ValueStack(
                            value: top?.short ?? "–", detail: change?.short ?? (lift.tops.count > 1 ? "no change" : nil),
                            detailColor: change?.isGain == true ? .progress : .textSecondary, spokenDetail: change?.spoken)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if lifts.isEmpty { Text("Nothing planned or logged yet.").foregroundStyle(.textSecondary) }
        }
    }
}

extension ProgressRange {
    var phrase: String { self == .recent ? "in 12 weeks" : "all-time" }
}

/// The lift that gained the most, with its trend.
private struct TopMover: View {
    let lift: Lift
    let range: ProgressRange

    var body: some View {
        ValueRow {
            VStack(alignment: .leading, spacing: 4) {
                Text(range == .recent ? "Top mover in 12 weeks" : "Top mover, all-time").font(.subheadline).foregroundStyle(.textSecondary)
                Text(lift.exercise.label).font(.headline).foregroundStyle(.textPrimary)
                if let change = lift.tops.change {
                    Text(change.short).font(.title.bold().monospacedDigit()).foregroundStyle(.progress).accessibilityLabel(change.spoken)
                }
            }
        } value: {
            Chart(lift.tops) { t in
                LineMark(x: .value("Week", t.week), y: .value("kg", t.top.weightKg))
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                if t.id == lift.tops.last?.id { PointMark(x: .value("Week", t.week), y: .value("kg", t.top.weightKg)).symbolSize(90) }
            }
            .foregroundStyle(.progress)
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .frame(width: 110, height: 56)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .environment(\.colorScheme, .dark) // the card is navy in both themes
        .accessibilityElement(children: .combine)
    }
}

extension Date {
    /// A Monday as "This week" or "Week of 14 Dec".
    var weekLabel: String { self == Calendar.trainingWeek.dateInterval(of: .weekOfYear, for: .now)?.start ? "This week" : "Week of \(short)" }
}

/// Every logged workout by week, to open or correct it.
struct WorkoutList: View {
    let v: DataView

    var body: some View {
        let weeks = v.workoutsByWeek
        CardList {
            ForEach(weeks) { week in
                Section {
                    CardTitle(week.start?.weekLabel ?? "No date")
                    ForEach(week.sessions) { session in
                        WorkoutRow(v: v, session: session)
                    }
                }
            }
        }
        .overlay {
            if weeks.isEmpty { ContentUnavailableView("No Workouts Yet", systemImage: "figure.strengthtraining.traditional", description: Text("They show here once you log a set.")).emptyState() }
        }
        .navigationTitle("Workouts")
    }
}

/// Opens a logged workout.
struct WorkoutRow: View {
    let v: DataView
    let session: Session

    var body: some View {
        NavigationLink(value: Route.workout(sessionId: session.id)) {
            ValueRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text(v.name(of: session)).fontWeight(.medium).foregroundStyle(.textPrimary)
                    Text([v.date[session.id]?.formatted(.dateTime.weekday(.wide).day().month()), session.gymId.flatMap { v.gym[$0]?.name }]
                        .compactMap(\.self).joined(separator: " · ")).font(.footnote).foregroundStyle(.textSecondary)
                }
            } value: {
                Text(v.sets(in: session.id).count.counted("set")).monospacedDigit().foregroundStyle(.textSecondary).fixedSize()
            }
            .accessibilityElement(children: .combine)
        }
    }
}

struct RangePicker: View {
    @Binding var range: ProgressRange

    var body: some View {
        Picker("Range", selection: $range) {
            Text("12 Weeks").tag(ProgressRange.recent)
            Text("All Time").tag(ProgressRange.allTime)
        }
        .pickerStyle(.segmented)
    }
}

/// One exercise's top weight over time, its history and its settings.
struct ExerciseProgress: View {
    let v: DataView
    let exerciseId: String
    @State var range: ProgressRange
    @State private var editing: Exercise?
    @ScaledMetric(relativeTo: .largeTitle) private var weightSize = 48

    var body: some View {
        if let exercise = v.exercise[exerciseId] {
            let tops = v.tops(exerciseId, over: range, at: .now)
            CardList {
                // In a header, because the rounded corners of a row cut into the text.
                Section {} header: { title(exercise) }
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        RangePicker(range: $range)
                        summary(tops)
                    }
                    .padding(.vertical, 6)
                    if range == .allTime, let best = tops.allTimeBest { LabeledValue("Best ever", "\(best.top.short) · \(best.date.short)") }
                }
                if let entry = exercise.catalogueId.flatMap({ Catalogue.shared[$0] }) {
                    NavigationLink(value: Route.catalogue(id: entry.id)) {
                        ExerciseRow(name: "How to do it", detail: entry.name, catalogueId: entry.id)
                    }
                }
                ForEach(months(tops), id: \.month) { month in
                    Section {
                        CardTitle(month.month.formatted(.dateTime.month(.wide).year()))
                        ForEach(month.tops, content: line)
                    }
                }
            }
            .navigationTitle(exercise.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text("") } // the name is on the page: the bar would cut it off
                ToolbarItem(placement: .topBarTrailing) { Button("Edit") { editing = exercise } }
            }
            .sheet(item: $editing) { e in NavigationStack { ExerciseForm(exercise: e, showsCancel: true) } }
        } else {
            ContentUnavailableView("Exercise Not Found", systemImage: "questionmark.circle").emptyState()
        }
    }

    /// In place of the large title of the navigation bar, which has room for one line only.
    private func title(_ exercise: Exercise) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(exercise.label).font(.largeTitle.bold()).foregroundStyle(.textPrimary)
            Text([exercise.primaryMuscle, v.homeGym(of: exercise)?.name, exercise.archived ? "Archived" : nil].compactMap(\.self).joined(separator: " · "))
                .foregroundStyle(.textSecondary)
        }
        .font(.body)
        .textCase(nil)
        .listRowInsets(.init())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func summary(_ tops: [WeekTop]) -> some View {
        if let latest = tops.last {
            Group {
                ValueRow {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Format.kg(latest.top.weightKg)).font(.system(size: weightSize, weight: .bold).monospacedDigit()).foregroundStyle(.textPrimary)
                        Text("kg × \(latest.top.reps)").font(.title3.monospacedDigit()).foregroundStyle(.textSecondary)
                    }
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Format.kg(latest.top.weightKg)) kg, \(latest.top.reps.counted("rep"))")
                } value: {
                    if let change = tops.change { ProgressTag(change: change) }
                }
                .accessibilityElement(children: .combine)
                TopWeightChart(tops: tops).id(range)
            }
        } else {
            Text(v.tops(exerciseId, over: .allTime, at: .now).isEmpty ? "No sets logged yet." : "Not trained in the last 12 weeks.").foregroundStyle(.textSecondary)
        }
    }

    /// Newest first, by the month each week starts in.
    private func months(_ tops: [WeekTop]) -> [(month: Date, tops: [WeekTop])] {
        Dictionary(grouping: tops) { v.calendar.dateInterval(of: .month, for: $0.week)?.start ?? $0.week }
            .sorted { $0.key > $1.key }.map { ($0.key, $0.value.reversed()) }
    }

    /// Opens the workout with the top set, to review or correct it.
    private func line(_ t: WeekTop) -> some View {
        NavigationLink(value: Route.workout(sessionId: t.top.sessionId)) {
            ValueRow {
                Text(t.week.weekLabel).foregroundStyle(.textPrimary)
            } value: {
                Text(Format.summary(t.sets, unit: false)).fontWeight(.medium).monospacedDigit().foregroundStyle(.textPrimary)
            }
        }
    }
}

/// Top weight per week, on a real time axis: weeks without training show as a gap.
private struct TopWeightChart: View {
    let tops: [WeekTop]
    @State private var selected: Date?

    var body: some View {
        let kgs = tops.map(\.top.weightKg)
        let low = kgs.min() ?? 0, high = kgs.max() ?? 1
        let pad = max((high - low) * 0.2, high * 0.02, 0.5)
        // Nearest point to the finger.
        let touched = selected.flatMap { x in tops.min { abs($0.week.timeIntervalSince(x)) < abs($1.week.timeIntervalSince(x)) } }
        let shown = touched ?? tops.last
        let halfWeek: TimeInterval = 3.5 * 86400
        VStack(alignment: .leading, spacing: 8) {
            Text(touched.map { "\($0.week.weekLabel) · \($0.top.short)" } ?? "Top set of each week").font(.footnote.monospacedDigit()).foregroundStyle(.textSecondary)
            Chart(tops) { t in
                LineMark(x: .value("Week", t.week), y: .value("kg", t.top.weightKg))
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .accessibilityLabel(t.week.weekLabel)
                    .accessibilityValue("\(Format.kg(t.top.weightKg)) kg, \(t.top.reps) reps")
                if tops.count <= 24 || t.id == shown?.id {
                    // A ring in the colour of the card, so the points stand clear of the line.
                    PointMark(x: .value("Week", t.week), y: .value("kg", t.top.weightKg))
                        .symbolSize(t.id == shown?.id ? 260 : 130).foregroundStyle(Color.cardBackground)
                        .accessibilityHidden(true)
                    PointMark(x: .value("Week", t.week), y: .value("kg", t.top.weightKg))
                        .symbolSize(t.id == shown?.id ? 150 : 55)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.tint)
            .chartXScale(domain: (tops[0].week.addingTimeInterval(-halfWeek))...(tops[tops.count - 1].week.addingTimeInterval(halfWeek)))
            .chartYScale(domain: max(0, low - pad)...(high + pad))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().foregroundStyle(Color.textSecondary) } }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Color.track)
                    AxisValueLabel().foregroundStyle(Color.textSecondary)
                }
            }
            .chartXSelection(value: $selected)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge) // the dates would overlap
            .frame(height: 190)
        }
    }
}
