import SwiftUI
import WorkoutCore

/// The Overview page of Stats: totals, the last three months at a glance and the latest workouts. Sections of a List.
struct StatsOverview: View {
    let v: DataView

    var body: some View {
        let now = Date.now
        let totals = v.totals(at: now)
        if totals.workouts == 0 {
            Section {
                ContentUnavailableView("No Workouts Yet", systemImage: "figure.strengthtraining.traditional", description: Text("Your totals show here once you log a set.")).emptyState()
            }
        } else {
            Section { headline(totals) }
            Section {
                ActivityGrid(weeks: v.activity(weeks: 13, at: now)).padding(.vertical, 4)
            }
            Section {
                ForEach(v.recentWorkouts(3)) { WorkoutRow(v: v, session: $0) }
                NavigationLink(value: Route.workouts) {
                    ValueRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("All Workouts").fontWeight(.medium).foregroundStyle(.textPrimary)
                            Text("\(Format.total(totals.liftedKg)) kg lifted in \(Format.total(Double(totals.sets))) \(totals.sets == 1 ? "set" : "sets")")
                                .font(.footnote).foregroundStyle(.textSecondary)
                        }
                    } value: {
                        Text(Format.total(Double(totals.workouts))).monospacedDigit().foregroundStyle(.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// Side by side, or below each other when large text doesn't fit.
    private func headline(_ totals: TrainingTotals) -> some View {
        let week = v.progress(inWeekOf: .now)
        let streak = v.weekStreak(at: .now)
        let done = week.planned == 0 ? week.extra + week.done : week.done
        let extra = week.planned > 0 && week.extra > 0 ? "\n+\(week.extra) extra" : ""
        let figures = Group {
            Figure(value: done, goal: week.planned == 0 ? nil : week.planned, label: "\(done == 1 && week.planned == 0 ? "workout" : "workouts")\nthis week\(extra)")
            Figure(value: totals.thisMonth, label: "\(totals.thisMonth == 1 ? "workout" : "workouts")\nthis month")
            Figure(value: streak.current, label: "week streak\nbest is \(streak.best)")
        }
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) { figures }
            VStack(alignment: .leading, spacing: 16) { figures }
        }
        .padding(.vertical, 4)
    }
}

/// A big number, optionally out of a goal, with what it counts below it.
private struct Figure: View {
    let value: Int
    var goal: Int?
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(Text("\(value)").bold().foregroundStyle(.textPrimary))\(Text(goal.map { "/\($0)" } ?? "").foregroundStyle(.textSecondary))")
                .font(.title.monospacedDigit())
            Text(label).font(.subheadline).foregroundStyle(.textSecondary)
        }
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value)\(goal.map { " of \($0)" } ?? "") \(label.replacing("\n", with: " "))")
    }
}

/// A square per day and a column per week, darker for more sets, as wide as the card.
private struct ActivityGrid: View {
    let weeks: [ActivityWeek]
    private let gap = 4.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack { title; Spacer(minLength: 12); legend }
                VStack(alignment: .leading, spacing: 8) { title; legend }
            }
            Grid(alignment: .leading, horizontalSpacing: gap, verticalSpacing: gap) {
                GridRow {
                    Text(" ")
                    ForEach(weeks.indices, id: \.self) { x in
                        // Wider than its column, so it must not take part in the layout.
                        Color.clear.frame(height: 1).overlay(alignment: .bottomLeading) { Text(months[x] ?? "").fixedSize() }
                    }
                }
                ForEach(0..<7, id: \.self) { y in
                    GridRow {
                        Text(y.isMultiple(of: 2) && y < 6 ? weeks[0].days[y].date.formatted(.dateTime.weekday(.abbreviated)) : " ").fixedSize().padding(.trailing, 4)
                        ForEach(weeks) { week in
                            // The current week stops at today.
                            square(y < week.days.count ? Self.shade(week.days[y].level) : .clear)
                        }
                    }
                }
            }
            .font(.caption2).foregroundStyle(.textSecondary)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge) // the weekdays take their room from the squares
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Activity")
        .accessibilityValue("Trained on \(weeks.flatMap(\.days).filter { $0.sets > 0 }.count.counted("day")) in the last 3 months")
    }

    private var title: some View { Text("Last 3 months").font(.headline).foregroundStyle(.textPrimary) }

    private var legend: some View {
        HStack(spacing: gap) {
            Text("Fewer").padding(.trailing, 2)
            ForEach(0..<5, id: \.self) { square(Self.shade($0)).frame(width: 12) }
            Text("More").padding(.leading, 2)
        }
        .font(.caption).foregroundStyle(.textSecondary)
        .fixedSize()
    }

    private func square(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(color).aspectRatio(1, contentMode: .fit)
    }

    /// Month names by the first week that starts in the month, leaving out one the next would overlap.
    private var months: [Int: String] {
        let calendar = Calendar.trainingWeek
        let starts = weeks.indices.filter { $0 == 0 || !calendar.isDate(weeks[$0].start, equalTo: weeks[$0 - 1].start, toGranularity: .month) }
        return Dictionary(uniqueKeysWithValues: starts.enumerated().compactMap { i, x in
            let end = i + 1 < starts.count ? starts[i + 1] : weeks.count
            return end - x < 2 ? nil : (x, weeks[x].start.formatted(.dateTime.month(.abbreviated)))
        })
    }

    private static func shade(_ level: Int) -> Color {
        level == 0 ? .control : .accentColor.opacity([0.3, 0.55, 0.78, 1][level - 1])
    }
}
