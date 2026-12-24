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
        List {
            Picker("Show", selection: $page) {
                Text("Overview").tag(Page.overview)
                Text("Muscles").tag(Page.muscles)
                Text("Lifts").tag(Page.lifts)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear).listRowInsets(.init())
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
        let volume = v.volume(weekOf: .now)
        Section {
            ForEach(volume, id: \.muscle) { VolumeRow(volume: $0) }
            if volume.isEmpty { Text("Nothing planned or logged this week.").foregroundStyle(.secondary) }
        } header: {
            Text("Sets per muscle · This week")
        } footer: {
            Text("Logged since Monday, of what your schedule adds up to. Primary muscle counts 1 set, secondary 0.5.")
        }
    }
}

private struct Lifts: View {
    let v: DataView
    @Binding var range: ProgressRange

    var body: some View {
        let now = Date.now
        let exercises = v.statsExercises(over: range, at: now)
        Section {
            RangePicker(range: $range)
            if let mover = v.topMover(exercises, over: range, at: now) {
                NavigationLink(value: Route.exercise(id: mover.exercise.id, range: range)) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Top mover \(range.phrase)").font(.footnote).foregroundStyle(.secondary)
                            Text(mover.exercise.label).fontWeight(.semibold)
                        }
                        Spacer()
                        Text("+\(Format.kg(mover.delta)) kg").fontWeight(.semibold).foregroundStyle(.tint).fixedSize()
                    }
                }
            }
            // 12 weeks: latest top set. All time: best set ever. Both with the change over the range.
            ForEach(exercises) { exercise in
                let tops = v.tops(exercise.id, over: range, at: now)
                let top = range == .allTime ? tops.allTimeBest?.top : tops.last?.top
                NavigationLink(value: Route.exercise(id: exercise.id, range: range)) {
                    LabeledContent(exercise.label) {
                        HStack(spacing: 10) {
                            if tops.weightChange != 0 { Text(tops.weightChange.signedKg).font(.footnote) }
                            Text(top?.short ?? "–")
                        }
                        .monospacedDigit().fixedSize()
                    }
                }
            }
        }
    }
}

extension ProgressRange {
    fileprivate var phrase: String { self == .recent ? "in 12 weeks" : "all-time" }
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
        List {
            ForEach(weeks) { week in
                Section(week.start?.weekLabel ?? "No date") {
                    ForEach(week.sessions) { session in
                        WorkoutRow(v: v, session: session)
                    }
                }
            }
        }
        .overlay {
            if weeks.isEmpty { ContentUnavailableView("No Workouts Yet", systemImage: "figure.strengthtraining.traditional", description: Text("They show here once you log a set.")) }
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
            LabeledContent {
                Text(v.sets(in: session.id).count.counted("set")).monospacedDigit()
            } label: {
                Text(v.name(of: session))
                Text([v.date[session.id]?.formatted(.dateTime.weekday(.wide).day().month()), session.gymId.flatMap { v.gym[$0]?.name }]
                    .compactMap(\.self).joined(separator: " · "))
            }
        }
    }
}

private struct RangePicker: View {
    @Binding var range: ProgressRange

    var body: some View {
        Picker("Range", selection: $range) {
            Text("12 Weeks").tag(ProgressRange.recent)
            Text("All Time").tag(ProgressRange.allTime)
        }
        .pickerStyle(.segmented)
    }
}

private struct VolumeRow: View {
    let volume: MuscleVolume

    var body: some View {
        let share = volume.planned > 0 ? min(1, volume.logged / volume.planned) : volume.logged > 0 ? 1 : 0
        VStack(spacing: 6) {
            LabeledContent(volume.muscle) { Text("\(number(volume.logged)) / \(number(volume.planned))").monospacedDigit() }
            ProgressView(value: share).opacity(share < 1 ? 0.6 : 1).accessibilityHidden(true)
        }
        .padding(.vertical, 4)
    }

    private func number(_ n: Double) -> String { n.formatted(.number.precision(.fractionLength(0...1))) }
}

extension Double {
    /// "+2.5" or "−5"
    var signedKg: String { (self > 0 ? "+" : "−") + Format.kg(abs(self)) }
}

/// One exercise's top weight over time, its history and its settings.
struct ExerciseProgress: View {
    let v: DataView
    let exerciseId: String
    @State var range: ProgressRange
    @State private var editing: Exercise?

    var body: some View {
        if let exercise = v.exercise[exerciseId] {
            let tops = v.tops(exerciseId, over: range, at: .now)
            List {
                Section {
                    RangePicker(range: $range)
                    summary(tops)
                    if range == .allTime, let best = tops.allTimeBest {
                        LabeledContent("Best ever") { Text("\(best.top.short) · \(best.date.short)").monospacedDigit() }
                    }
                } header: {
                    Text([exercise.primaryMuscle, v.homeGym(of: exercise)?.name, exercise.archived ? "Archived" : nil].compactMap(\.self).joined(separator: " · "))
                } footer: {
                    Text("Top set of each week.")
                }
                if let entry = exercise.catalogueId.flatMap({ Catalogue.shared[$0] }) {
                    NavigationLink(value: Route.catalogue(id: entry.id)) {
                        ExerciseRow(name: "How to do it", detail: entry.name, catalogueId: entry.id)
                    }
                }
                ForEach(months(tops), id: \.month) { month in
                    Section(month.month.formatted(.dateTime.month(.wide).year())) { ForEach(month.tops, content: line) }
                }
            }
            .navigationTitle(exercise.label)
            .toolbar { Button("Edit") { editing = exercise } }
            .sheet(item: $editing) { e in NavigationStack { ExerciseForm(exercise: e, showsCancel: true) } }
        } else {
            ContentUnavailableView("Exercise Not Found", systemImage: "questionmark.circle")
        }
    }

    @ViewBuilder private func summary(_ tops: [WeekTop]) -> some View {
        if let latest = tops.last {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Format.kg(latest.top.weightKg)).font(.largeTitle.bold().monospacedDigit())
                    Text("kg").foregroundStyle(.secondary)
                    if tops.weightChange != 0 { Text("\(tops.weightChange.signedKg) kg \(range.phrase)").foregroundStyle(.tint).padding(.leading, 6) }
                }
                TopWeightChart(tops: tops).id(range)
            }
            .padding(.vertical, 6)
        } else {
            Text(v.tops(exerciseId, over: .allTime, at: .now).isEmpty ? "No sets logged yet." : "Not trained in the last 12 weeks.").foregroundStyle(.secondary)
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
            LabeledContent(t.week.weekLabel) { Text(Format.summary(t.sets, unit: false)).monospacedDigit() }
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
        // Nearest point to the finger; the latest one until something is touched.
        let shown = selected.flatMap { x in tops.min { abs($0.week.timeIntervalSince(x)) < abs($1.week.timeIntervalSince(x)) } } ?? tops.last
        let halfWeek: TimeInterval = 3.5 * 86400
        VStack(alignment: .leading, spacing: 8) {
            if let shown {
                Text("\(shown.week.weekLabel) · \(shown.top.short)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            Chart(tops) { t in
                LineMark(x: .value("Week", t.week), y: .value("kg", t.top.weightKg))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .accessibilityLabel(t.week.weekLabel)
                    .accessibilityValue("\(Format.kg(t.top.weightKg)) kg, \(t.top.reps) reps")
                if tops.count <= 24 || t.id == shown?.id {
                    PointMark(x: .value("Week", t.week), y: .value("kg", t.top.weightKg))
                        .symbolSize(t.id == shown?.id ? 110 : 45)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.tint)
            .chartXScale(domain: (tops[0].week.addingTimeInterval(-halfWeek))...(tops[tops.count - 1].week.addingTimeInterval(halfWeek)))
            .chartYScale(domain: max(0, low - pad)...(high + pad))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
            .chartXSelection(value: $selected)
            .frame(height: 190)
        }
    }
}
