import Foundation

// Body weight lives in Apple Health only: it is not part of the snapshot, the outbox or Supabase.

/// One weight in Apple Health.
public struct WeightReading: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public let kg: Double
    /// The app or device it came from.
    public let source: String
    /// Logged by this app. Apple Health lets an app delete only its own entries.
    public let isOwn: Bool

    public init(id: UUID = UUID(), date: Date, kg: Double, source: String, isOwn: Bool) {
        self.id = id
        self.date = date
        self.kg = kg
        self.source = source
        self.isOwn = isOwn
    }
}

/// One point of the graph: a day with at least one reading.
public struct WeightDay: Equatable, Identifiable, Sendable {
    /// Midnight.
    public let date: Date
    /// Average of the day's readings.
    public let kg: Double
    /// Average of this day and those of the six days before it that have a reading.
    public let average: Double

    public var id: Date { date }
}

public struct WeightHistory: Equatable, Sendable {
    /// Newest first.
    public let readings: [WeightReading]
    /// Oldest first.
    public let days: [WeightDay]
    private let calendar: Calendar

    /// Weights the app accepts, in kg. Anything outside is a typing mistake.
    public static let accepted = 20.0...400.0

    public init(_ readings: [WeightReading] = [], calendar: Calendar = .trainingWeek) {
        self.calendar = calendar
        self.readings = readings.sorted { $0.date > $1.date }
        let byDay = Dictionary(grouping: readings) { calendar.startOfDay(for: $0.date) }
            .map { (date: $0.key, kg: $0.value.reduce(0) { $0 + $1.kg } / Double($0.value.count)) }
            .sorted { $0.date < $1.date }
        var first = 0
        days = byDay.indices.map { i in
            let from = calendar.date(byAdding: .day, value: -6, to: byDay[i].date)!
            while byDay[first].date < from { first += 1 }
            let week = byDay[first...i]
            return WeightDay(date: byDay[i].date, kg: byDay[i].kg, average: week.reduce(0) { $0 + $1.kg } / Double(week.count))
        }
    }

    public var latest: WeightReading? { readings.first }

    /// What the log sheet starts on: the latest weight, in the 0.1 kg steps it moves in.
    public var suggestedKg: Double? { latest.map { ($0.kg * 10).rounded() / 10 } }

    /// The averages also count days from just before the range.
    public func days(over range: ProgressRange, at now: Date) -> [WeightDay] {
        let start = range.start(at: now, calendar: calendar)
        return days.filter { $0.date >= start }
    }

    public func readings(over range: ProgressRange, at now: Date) -> [WeightReading] {
        let start = range.start(at: now, calendar: calendar)
        return readings.filter { $0.date >= start }
    }
}

extension [WeightDay] {
    /// Change of the 7-day average from the first to the last day, so one heavy day hardly counts.
    /// nil when there is nothing to compare.
    public var change: Double? {
        guard count > 1, let first, let last else { return nil }
        return last.average - first.average
    }
}
