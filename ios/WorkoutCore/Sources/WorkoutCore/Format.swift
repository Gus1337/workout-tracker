import Foundation

public enum Format {
    /// 45 → "45", 31.25 → "31.25", 41.50 → "41.5"
    public static func kg(_ n: Double) -> String {
        let r = (n * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(r)
    }

    /// 78 → "78.0", 78.35 → "78.4". Body weight always shows one decimal.
    public static func bodyKg(_ n: Double) -> String { String(format: "%.1f", (n * 10).rounded() / 10) }

    /// 179662.4 → "179 662", for large totals. Grouped with a thin space in every region: weights always
    /// have a decimal point, so where "." separates thousands "179.662" would read as a fraction.
    public static func total(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "en_US"))).replacing(",", with: "\u{202F}")
    }

    /// "77.5 kg × 8 · 7", or "45 × 6 · 40 × 7" when weights differ between sets.
    public static func summary(_ sets: [SetLog], unit: Bool = true) -> String {
        guard let first = sets.first else { return "" }
        if sets.allSatisfy({ $0.weightKg == first.weightKg }) {
            return "\(kg(first.weightKg))\(unit ? " kg" : "") × " + sets.map { String($0.reps) }.joined(separator: " · ")
        }
        return sets.map { "\(kg($0.weightKg)) × \($0.reps)" }.joined(separator: " · ")
    }
}

/// ISO timestamps, in the form Supabase uses.
public enum Timestamp {
    /// "2026-12-14T10:00:00.000Z"
    public static func string(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    /// Accepts any number of fractional digits (Postgres sends up to 6) and either "Z" or "+00:00".
    public static func date(_ iso: String) -> Date? {
        var text = iso
        var fraction = 0.0
        if let r = text.range(of: #"\.\d+"#, options: .regularExpression) {
            fraction = Double("0" + text[r]) ?? 0
            text.removeSubrange(r)
        }
        return (try? Date(text, strategy: .iso8601))?.addingTimeInterval(fraction)
    }

    /// Moves a timestamp to the day of `day`, keeping its time of day.
    public static func moved(_ date: Date, toDayOf day: Date, calendar: Calendar = .current) -> Date {
        let t = calendar.dateComponents([.hour, .minute, .second], from: date)
        return calendar.date(bySettingHour: t.hour!, minute: t.minute!, second: t.second!, of: day) ?? day
    }
}
