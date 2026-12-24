/// What a set row shows. nil = nothing entered yet (a new exercise has no defaults).
public struct SetValue: Hashable, Sendable {
    public var weightKg: Double?
    public var reps: Int?

    public init(weightKg: Double? = nil, reps: Int? = nil) {
        self.weightKg = weightKg
        self.reps = reps
    }

    init(_ s: SetLog) { self.init(weightKg: s.weightKg, reps: s.reps) }
}

/// One row of the logging table. Ported from SetTable in src/app/(app)/log/log-parts.tsx.
public struct SetRow: Equatable, Identifiable, Sendable {
    public let number: Int
    public let value: SetValue
    public let saved: SetLog?
    /// The saved set is better than the matching one last time.
    public let beatsLast: Bool

    public var id: Int { number }
    /// Saved, with no unsaved edit on top.
    public var isDone: Bool { saved.map(SetValue.init) == value }

    /// Prefill: draft → saved set → last time's matching set (else its last) → the row above → fallback.
    public static func rows(
        count: Int, drafts: [Int: SetValue] = [:], logged: [SetLog], last: [SetLog], fallback: SetValue = SetValue()
    ) -> [SetRow] {
        var rows: [SetRow] = []
        for number in 1...max(1, count, logged.last?.setNumber ?? 0) {
            let saved = logged.first { $0.setNumber == number }
            let previous = number <= last.count ? last[number - 1] : last.last
            let value = drafts[number] ?? (saved ?? previous).map(SetValue.init) ?? rows.last?.value ?? fallback
            rows.append(SetRow(number: number, value: value, saved: saved, beatsLast: saved?.beats(previous) ?? false))
        }
        return rows
    }
}
