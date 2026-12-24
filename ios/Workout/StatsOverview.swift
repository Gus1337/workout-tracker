import SwiftUI
import WorkoutCore

/// The Overview page of Stats: totals, the year at a glance and the latest workouts. Sections of a List.
struct StatsOverview: View {
    let v: DataView

    var body: some View {
        let now = Date.now
        let totals = v.totals(at: now)
        if totals.workouts == 0 {
            Section {
                ContentUnavailableView("No Workouts Yet", systemImage: "figure.strengthtraining.traditional", description: Text("Your totals show here once you log a set."))
            }
        } else {
            Section {
                headline(totals, v.weekStreak(at: now))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lifted in total").font(.subheadline).foregroundStyle(.secondary)
                    Text("\(Format.total(totals.liftedKg)) kg").font(.title2.weight(.semibold).monospacedDigit())
                    Text("Weight × reps, over \(Format.total(Double(totals.sets))) \(totals.sets == 1 ? "set" : "sets")").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
            Section("Activity · Last 12 months") { ActivityGrid(weeks: v.activity(weeks: 53, at: now)).padding(.vertical, 4) }
            Section("Recent workouts") {
                ForEach(v.recentWorkouts(3)) { WorkoutRow(v: v, session: $0) }
                NavigationLink(value: Route.workouts) { LabeledContent("All Workouts", value: Format.total(Double(totals.workouts))) }
            }
        }
    }

    /// Side by side, or below each other when large text doesn't fit.
    private func headline(_ totals: TrainingTotals, _ streak: WeekStreak) -> some View {
        let figures = Group {
            Figure(label: "Workouts", value: Format.total(Double(totals.workouts)))
            Figure(label: "This month", value: totals.thisMonth.formatted())
            Figure(label: "Week streak", value: streak.current.formatted(), note: "Best \(streak.best)")
        }
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) { figures }
            VStack(alignment: .leading, spacing: 12) { figures }
        }
        .padding(.vertical, 4)
    }
}

private struct Figure: View {
    let label: String
    let value: String
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold).monospacedDigit())
            if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A square per day and a column per week, darker for more sets. Opens on today; scroll back for the rest.
private struct ActivityGrid: View {
    let weeks: [ActivityWeek]
    @ScaledMetric(relativeTo: .caption2) private var square = 12.0
    private let gap = 3.0

    private var step: Double { square + gap }
    /// Room for the month names above the squares.
    private var top: Double { square + 6 }

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                weekdays
                ScrollView(.horizontal) { grid }
                    .scrollIndicators(.hidden)
                    .defaultScrollAnchor(.trailing)
            }
            legend
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Activity")
        .accessibilityValue("Trained on \(weeks.flatMap(\.days).filter { $0.sets > 0 }.count.counted("day")) in the last 12 months")
    }

    private var grid: some View {
        Canvas { context, _ in
            for (x, week) in weeks.enumerated() {
                for (y, day) in week.days.enumerated() {
                    let rect = CGRect(x: Double(x) * step, y: top + Double(y) * step, width: square, height: square)
                    context.fill(Path(roundedRect: rect, cornerRadius: 3), with: Self.shade(day.level))
                }
            }
            for (x, name) in months {
                context.draw(Text(name).font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: Double(x) * step, y: 0), anchor: .topLeading)
            }
        }
        .frame(width: Double(weeks.count) * step - gap, height: top + 7 * step - gap)
    }

    /// Monday, Wednesday and Friday, next to their rows.
    private var weekdays: some View {
        VStack(alignment: .leading, spacing: gap) {
            ForEach(0..<7, id: \.self) { i in
                Text(i.isMultiple(of: 2) && i < 6 ? weeks[0].days[i].date.formatted(.dateTime.weekday(.abbreviated)) : " ")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize().frame(height: square)
            }
        }
        .padding(.top, top)
    }

    private var legend: some View {
        HStack(spacing: gap) {
            Text("Fewer sets").padding(.trailing, 3)
            ForEach(0..<5, id: \.self) { level in
                Canvas { context, size in
                    context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 3), with: Self.shade(level))
                }
                .frame(width: square, height: square)
            }
            Text("More").padding(.leading, 3)
        }
        .font(.caption2).foregroundStyle(.secondary)
    }

    /// Each month at the first week that starts in it, leaving out one the next would overlap.
    private var months: [(Int, String)] {
        let calendar = Calendar.trainingWeek
        let starts = weeks.indices.filter { $0 == 0 || !calendar.isDate(weeks[$0].start, equalTo: weeks[$0 - 1].start, toGranularity: .month) }
        return starts.enumerated().compactMap { i, x in
            let end = i + 1 < starts.count ? starts[i + 1] : weeks.count
            return end - x < 3 ? nil : (x, weeks[x].start.formatted(.dateTime.month(.abbreviated)))
        }
    }

    private static func shade(_ level: Int) -> GraphicsContext.Shading {
        level == 0 ? .color(Color(.tertiarySystemFill)) : .color(.accentColor.opacity(Double(level) / 4))
    }
}
