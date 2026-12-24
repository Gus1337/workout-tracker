import Charts
import SwiftUI
import WorkoutCore

struct StatsView: View {
    var body: some View {
        NavigationStack {
            WithData { v in
                if let meso = v.activeMesocycle {
                    MesocycleStats(v: v, meso: meso)
                } else {
                    ContentUnavailableView("No Active Mesocycle", systemImage: "chart.bar", description: Text("Each exercise still shows its progress under Exercises."))
                }
            }
            .navigationTitle("Stats")
            .routes()
        }
    }
}

private struct MesocycleStats: View {
    let v: DataView
    let meso: Mesocycle
    @State private var range = ProgressRange.mesocycle

    var body: some View {
        let week = v.currentWeek(of: meso)
        let exercises = v.statsExercises(for: meso, over: range)
        List {
            Section {
                ForEach(v.volume(of: meso, week: week), id: \.muscle) { VolumeRow(volume: $0) }
            } header: {
                Text("Sets per muscle · Week \(week)")
            } footer: {
                Text("Primary muscle counts 1 set, secondary 0.5.")
            }
            Section("Progress") {
                RangePicker(range: $range)
                if let mover = v.topMover(exercises, over: range, in: meso) {
                    NavigationLink(value: Route.exercise(id: mover.exercise.id, range: range)) {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(range == .lifetime ? "Top mover all-time" : "Top mover this mesocycle").font(.footnote).foregroundStyle(.secondary)
                                Text(mover.exercise.label).fontWeight(.semibold)
                            }
                            Spacer()
                            Text("+\(Format.kg(mover.delta)) kg").fontWeight(.semibold).foregroundStyle(.tint).fixedSize()
                        }
                    }
                }
                // Mesocycle: latest top set. Lifetime: best set ever. Both with the change over the range.
                ForEach(exercises) { exercise in
                    let tops = v.tops(exercise.id, over: range, in: meso)
                    let top = range == .lifetime ? tops.allTimeBest?.top : tops.last?.top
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
}

private struct RangePicker: View {
    @Binding var range: ProgressRange

    var body: some View {
        Picker("Range", selection: $range) {
            Text("Mesocycle").tag(ProgressRange.mesocycle)
            Text("Lifetime").tag(ProgressRange.lifetime)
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
            let meso = v.progressMesocycle(exerciseId)
            List {
                Section {
                    RangePicker(range: $range)
                    if range == .lifetime {
                        let tops = v.lifetimeTops(exerciseId)
                        summary(tops, suffix: "all-time")
                        if let best = tops.allTimeBest {
                            LabeledContent("Best ever") { Text("\(best.top.short) · \(best.tag)").monospacedDigit() }
                        }
                    } else {
                        summary(meso.map { v.weeklyTops(exerciseId, in: $0.id) } ?? [], suffix: "this mesocycle", weeks: meso?.weeks)
                    }
                } header: {
                    Text([exercise.primaryMuscle, v.homeGym(of: exercise)?.name, range == .mesocycle ? meso.map { "Mesocycle \($0.number)" } : nil, exercise.archived ? "Archived" : nil]
                        .compactMap(\.self).joined(separator: " · "))
                } footer: {
                    Text("Top set of each week.")
                }
                if let entry = exercise.catalogueId.flatMap({ Catalogue.shared[$0] }) {
                    NavigationLink(value: Route.catalogue(id: entry.id)) {
                        ExerciseRow(name: "How to do it", detail: entry.name, catalogueId: entry.id)
                    }
                }
                if range == .lifetime {
                    let best = v.bestPerMesocycle(exerciseId)
                    if best.count > 1 {
                        Section("Best per mesocycle") {
                            ScrollView(.horizontal) {
                                HStack(spacing: 24) {
                                    ForEach(best.reversed()) { t in
                                        VStack {
                                            Text(Format.kg(t.top.weightKg)).font(.title3.weight(.semibold).monospacedDigit())
                                            Text("M\(t.mesocycle?.number ?? 0)").font(.footnote).foregroundStyle(.secondary)
                                        }
                                        .accessibilityElement(children: .combine)
                                    }
                                }
                            }
                            .scrollIndicators(.hidden)
                        }
                    }
                    ForEach(v.lifetimeTops(exerciseId).runs.reversed()) { run in
                        Section(run.weeks[0].mesocycle.map { "Mesocycle \($0.number)" } ?? "Freestyle") { history(run.weeks) }
                    }
                } else if let meso {
                    let tops = v.weeklyTops(exerciseId, in: meso.id)
                    if !tops.isEmpty { Section("History") { history(tops) } }
                }
            }
            .navigationTitle(exercise.label)
            .toolbar { Button("Edit") { editing = exercise } }
            .sheet(item: $editing) { e in NavigationStack { ExerciseForm(exercise: e, showsCancel: true) } }
        } else {
            ContentUnavailableView("Exercise Not Found", systemImage: "questionmark.circle")
        }
    }

    @ViewBuilder private func summary(_ tops: [WeekTop], suffix: String, weeks: Int? = nil) -> some View {
        if let latest = tops.last {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Format.kg(latest.top.weightKg)).font(.largeTitle.bold().monospacedDigit())
                    Text("kg").foregroundStyle(.secondary)
                    if tops.weightChange != 0 { Text("\(tops.weightChange.signedKg) kg \(suffix)").foregroundStyle(.tint).padding(.leading, 6) }
                }
                TopWeightChart(tops: tops, weeks: weeks).id(weeks)
            }
            .padding(.vertical, 6)
        } else {
            Text("No sets logged yet.").foregroundStyle(.secondary)
        }
    }

    /// Newest first. A freestyle workout's line opens it, to review or correct it.
    private func history(_ tops: [WeekTop]) -> some View {
        ForEach(tops.reversed()) { t in
            let session = v.session[t.top.sessionId]
            let freestyle = session?.isFreestyle ?? false
            let line = LabeledContent(t.week.map { "Week \($0)" + (freestyle ? " · freestyle" : "") } ?? t.tag) {
                Text(Format.summary(t.sets, unit: false)).monospacedDigit()
            }
            if let session, freestyle { NavigationLink(value: Route.freestyle(sessionId: session.id)) { line } } else { line }
        }
    }
}

/// Consecutive weeks of the same mesocycle, or consecutive freestyle workouts.
private struct Run: Identifiable {
    let start: Int
    var weeks: [WeekTop]
    var id: String { weeks[0].id }
}

extension [WeekTop] {
    fileprivate var runs: [Run] {
        var runs: [Run] = []
        for (i, t) in enumerated() {
            if let last = runs.last, last.weeks[0].mesocycle?.id == t.mesocycle?.id {
                runs[runs.count - 1].weeks.append(t)
            } else {
                runs.append(Run(start: i, weeks: [t]))
            }
        }
        return runs
    }
}

extension WeekTop {
    /// "M12 W3", or the date of a freestyle workout outside a mesocycle.
    fileprivate var tag: String {
        if let mesocycle, let week { return "M\(mesocycle.number) W\(week)" }
        return at?.shortDate ?? "Freestyle"
    }
}

/// Top weight per week. `weeks` set: one mesocycle, a slot for each of its weeks. nil: all of
/// history, a slot per trained week, with a divider where each mesocycle starts.
private struct TopWeightChart: View {
    let tops: [WeekTop]
    let weeks: Int?
    @State private var selected: Int?

    private var points: [(x: Int, top: WeekTop)] { tops.enumerated().map { (weeks == nil ? $0.offset : $0.element.week ?? 1, $0.element) } }

    var body: some View {
        let points = points
        let kgs = tops.map(\.top.weightKg)
        let low = kgs.min() ?? 0, high = kgs.max() ?? 1
        let pad = max((high - low) * 0.2, high * 0.02, 0.5)
        let first = weeks == nil ? 0 : 1
        let end = weeks.map { max($0, points.last?.x ?? 1) } ?? tops.count - 1
        let runs = weeks == nil ? tops.runs : []
        // Nearest point to the finger; the latest one until something is touched.
        let shown = selected.flatMap { x in points.min { abs($0.x - x) < abs($1.x - x) } } ?? points.last
        VStack(alignment: .leading, spacing: 8) {
            if let shown {
                Text("\(shown.top.tag) · \(shown.top.top.short)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(runs.dropFirst()) { run in
                    RuleMark(x: .value("Start", Double(run.start) - 0.5)).foregroundStyle(.quaternary).lineStyle(StrokeStyle(lineWidth: 1))
                }
                ForEach(points, id: \.top.id) { p in
                    LineMark(x: .value("Week", Double(p.x)), y: .value("kg", p.top.top.weightKg))
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .accessibilityLabel(p.top.tag)
                        .accessibilityValue("\(Format.kg(p.top.top.weightKg)) kg, \(p.top.top.reps) reps")
                    if points.count <= 24 || p.x == shown?.x {
                        PointMark(x: .value("Week", Double(p.x)), y: .value("kg", p.top.top.weightKg))
                            .symbolSize(p.x == shown?.x ? 110 : 45)
                            .accessibilityHidden(true)
                    }
                }
            }
            .foregroundStyle(.tint)
            .chartXScale(domain: (Double(first) - 0.5)...(Double(end) + 0.5))
            .chartYScale(domain: max(0, low - pad)...(high + pad))
            .chartXAxis {
                // Marks sit on the left edge of each slot, so "centered" puts each label under its points.
                // The last slot needs a closing mark, which Charts only counts if it has a label (blank).
                if weeks != nil {
                    AxisMarks(values: (first...end + 1).map { Double($0) - 0.5 }) { mark in
                        let week = Int((mark.as(Double.self) ?? 0) + 0.5)
                        AxisValueLabel(centered: true) { Text(week <= end ? "W\(week)" : " ") }
                    }
                } else {
                    AxisMarks(values: runs.map { Double($0.start) - 0.5 } + [Double(end) + 0.5]) { mark in
                        let run = runs.first { Double($0.start) - 0.5 == mark.as(Double.self) }
                        AxisValueLabel(centered: true, collisionResolution: .greedy(minimumSpacing: 4)) {
                            Text(run.map { $0.weeks[0].mesocycle.map { "M\($0.number)" } ?? "F" } ?? " ")
                        }
                    }
                }
            }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
            .chartXSelection(value: Binding(get: { selected.map(Double.init) }, set: { if let x = $0 { selected = Int(x.rounded()) } }))
            .frame(height: 190)
        }
    }
}
