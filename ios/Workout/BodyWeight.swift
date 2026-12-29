import Charts
import SwiftUI
import WorkoutCore

/// Body weight on Today: the latest reading and how it moved. Opens the history.
struct WeightCard: View {
    @Environment(AppModel.self) private var model
    @State private var logging = false

    var body: some View {
        let weight = model.weight
        switch weight.status {
        case .checking, .unavailable: EmptyView()
        case .notConnected: connect.card()
        case .connected:
            NavigationLink(value: Route.weight) { summary(weight).card() }
                .buttonStyle(.plain)
                // On top of the link, not in it, so each can be tapped on its own.
                .overlay(alignment: .topTrailing) {
                    Button { logging = true } label: {
                        Image(systemName: "plus").font(.system(size: 17, weight: .bold)).foregroundStyle(.onAccentSoft)
                            .frame(width: 36, height: 36).background(.accentSoft, in: .circle)
                            .frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(12)
                    .accessibilityLabel("Log Weight")
                }
                .sheet(isPresented: $logging) { WeightForm() }
        }
    }

    private var connect: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Body weight").foregroundStyle(.textSecondary)
            Text("See your weight from Apple Health here, and log it from this app.").foregroundStyle(.textPrimary)
            // iOS 27 asks, and doesn't tell the app what was chosen.
            Text("If asked how much to share, choose all recorded data. Otherwise the graph starts 30 days ago.")
                .font(.subheadline).foregroundStyle(.textSecondary)
            Button("Connect Apple Health", systemImage: "heart.text.square") {
                Task {
                    do { try await model.weight.connect() } catch { model.problem = error.localizedDescription }
                }
            }
            .buttonStyle(SecondaryButtonStyle(fill: .control))
        }
    }

    private func summary(_ weight: WeightLog) -> some View {
        let days = weight.history.days(over: .recent, at: .now)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Body weight").foregroundStyle(.textSecondary)
                if let latest = weight.history.latest {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Format.bodyKg(latest.kg)).font(.title.bold().monospacedDigit()).foregroundStyle(.textPrimary)
                        Text("kg · \(latest.date.relativeDay)").foregroundStyle(.textSecondary)
                    }
                    Text(days.changeText(over: .recent)).font(.subheadline).foregroundStyle(.textSecondary)
                } else if weight.problem == nil {
                    NoWeights()
                }
                if let problem = weight.problem { WeightProblem(message: problem) }
            }
            .padding(.trailing, 36) // clear of the plus button
            if days.count > 1 {
                WeightChart(days: days, selected: .constant(nil), showsAxes: false).frame(height: 90).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Every reading in Apple Health, with the graph on top.
struct WeightHistoryView: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .largeTitle) private var weightSize = 48 // as on an exercise's page
    @State private var range = ProgressRange.recent
    @State private var selected: Date?
    @State private var logging = false
    @State private var deleting: WeightReading?

    var body: some View {
        let weight = model.weight
        let days = weight.history.days(over: range, at: .now)
        CardList {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    RangePicker(range: $range)
                    if let problem = weight.problem { WeightProblem(message: problem) }
                    if let last = days.last {
                        graph(days, last)
                    } else if weight.history.latest != nil {
                        Text("Not weighed in the last 12 weeks.").foregroundStyle(.textSecondary)
                    } else if weight.problem == nil {
                        NoWeights()
                    }
                }
                .padding(.vertical, 6)
            } footer: {
                if !days.isEmpty { Footnote("Dots are days, the line is the 7-day average. The change is measured on the line.") }
            }
            ForEach(months(weight.history.readings(over: range, at: .now)), id: \.month) { month in
                Section {
                    CardTitle(month.month.formatted(.dateTime.month(.wide).year()))
                    ForEach(month.readings, content: row)
                }
            }
        }
        .navigationTitle("Body Weight")
        .toolbar { Button("Log Weight", systemImage: "plus") { logging = true } }
        .onChange(of: range) { selected = nil }
        .sheet(isPresented: $logging) { WeightForm() }
        .alert(
            "Delete this weight?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
        ) { reading in
            Button("Delete", role: .destructive) {
                Task {
                    do { try await weight.delete(reading) } catch { model.problem = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { reading in Text("\(Format.bodyKg(reading.kg)) kg is removed from Apple Health too.") }
    }

    private func graph(_ days: [WeightDay], _ last: WeightDay) -> some View {
        // Nearest day to the finger. Until something is touched it is the latest reading, as on the card.
        let touched = selected.flatMap { x in days.min { abs($0.date.timeIntervalSince(x)) < abs($1.date.timeIntervalSince(x)) } }
        let shown = touched ?? last
        let kg = touched?.kg ?? model.weight.history.latest?.kg ?? last.kg
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Format.bodyKg(kg)).font(.system(size: weightSize, weight: .bold).monospacedDigit()).foregroundStyle(.textPrimary)
                    Text("kg · \(shown.date.relativeDay)").font(.title3).foregroundStyle(.textSecondary)
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                Text("7-day average \(Format.bodyKg(shown.average)) kg").font(.subheadline.monospacedDigit()).foregroundStyle(.textSecondary)
                Text(days.changeText(over: range)).font(.subheadline).foregroundStyle(.textSecondary)
            }
            if days.count > 1 { WeightChart(days: days, selected: $selected, showsAxes: true).frame(height: 190).id(range) }
        }
    }

    private func row(_ reading: WeightReading) -> some View {
        ValueRow {
            VStack(alignment: .leading, spacing: 2) {
                Text(reading.date.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute())).foregroundStyle(.textPrimary)
                Text(reading.source).font(.footnote).foregroundStyle(.textSecondary)
            }
        } value: {
            Text("\(Format.bodyKg(reading.kg)) kg").fontWeight(.medium).monospacedDigit().foregroundStyle(.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .swipeActions {
            if reading.isOwn { Button("Delete") { deleting = reading }.tint(.red) }
        }
    }

    /// Newest first.
    private func months(_ readings: [WeightReading]) -> [(month: Date, readings: [WeightReading])] {
        Dictionary(grouping: readings) { Calendar.trainingWeek.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
            .sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }
}

/// Adds a weight to Apple Health.
private struct WeightForm: View {
    private enum Field { case weight }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var kg: Double?
    @State private var date = Date.now
    @State private var saving = false
    /// Errors show here, not through the model: its alert can't open on top of a sheet.
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            CardList {
                Section {
                    StepField(
                        label: "Weight", unit: "kg", value: kg, step: 0.1, limit: WeightHistory.accepted.upperBound, decimals: true,
                        focus: $focus, field: .weight
                    ) { kg = $0 }
                        .padding(.vertical, 8)
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 } // or the line starts at "kg"
                    DatePicker("When", selection: $date, in: ...Date.now).foregroundStyle(.textPrimary)
                } footer: {
                    Footnote("Save adds it to Apple Health.")
                }
            }
            .navigationTitle("Log Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(saving || !(kg.map(WeightHistory.accepted.contains) ?? false))
                }
            }
            .problemAlert($problem)
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            kg = model.weight.history.suggestedKg
            if kg == nil { focus = .weight }
        }
    }

    private func save() {
        guard let kg else { return }
        saving = true
        Task {
            do {
                try await model.weight.save(kg: kg, date: date)
                dismiss()
            } catch {
                problem = error.localizedDescription
                saving = false
            }
        }
    }
}

/// iOS doesn't tell an app that reading was refused: there just are no readings.
private struct NoWeights: View {
    var body: some View {
        Text("No weights found").font(.headline).foregroundStyle(.textPrimary)
        Text("Log one with +. If Apple Health already has some, allow reading under \(AppleHealth.permissionPath).")
            .font(.subheadline).foregroundStyle(.textSecondary)
    }
}

private struct WeightProblem: View {
    let message: String

    var body: some View {
        Label("Can't read Apple Health: \(message)", systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.textSecondary)
    }
}

/// A dot per day and the 7-day average as a line, on a real time axis.
private struct WeightChart: View {
    let days: [WeightDay]
    @Binding var selected: Date?
    let showsAxes: Bool

    var body: some View {
        let kgs = days.map(\.kg)
        let low = kgs.min() ?? 0, high = kgs.max() ?? 1
        let pad = max((high - low) * 0.1, 0.5)
        let shown = selected.flatMap { x in days.min { abs($0.date.timeIntervalSince(x)) < abs($1.date.timeIntervalSince(x)) } }
        Chart {
            PointPlot(days, x: .value("Day", \.date), y: .value("kg", \.kg)).symbolSize(showsAxes && days.count <= 100 ? 16 : 8).opacity(0.35)
            LinePlot(days, x: .value("Day", \.date), y: .value("7-day average", \.average))
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            if let shown {
                RuleMark(x: .value("Day", shown.date)).foregroundStyle(Color.track)
                PointMark(x: .value("Day", shown.date), y: .value("kg", shown.kg)).symbolSize(90)
            }
        }
        .foregroundStyle(.tint)
        .chartYScale(domain: (low - pad)...(high + pad))
        .chartXAxis(showsAxes ? .visible : .hidden)
        .chartYAxis(showsAxes ? .visible : .hidden)
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().foregroundStyle(Color.textSecondary) } }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(Color.track)
                AxisValueLabel().foregroundStyle(Color.textSecondary)
            }
        }
        .chartXSelection(value: $selected)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // the dates would overlap
    }
}

extension [WeightDay] {
    /// "−1.2 kg in 12 weeks"
    fileprivate func changeText(over range: ProgressRange) -> String {
        guard let change else { return isEmpty ? "Not weighed in the last 12 weeks" : "Weigh in on another day to see a graph" }
        let kg = Format.bodyKg(abs(change))
        return kg == "0.0" ? "No change \(range.phrase)" : "\(change > 0 ? "+" : "−")\(kg) kg \(range.phrase)"
    }
}

extension Date {
    /// "today", "yesterday" or "14 Dec"
    fileprivate var relativeDay: String {
        let calendar = Calendar.current
        return calendar.isDateInToday(self) ? "today" : calendar.isDateInYesterday(self) ? "yesterday" : short
    }
}
