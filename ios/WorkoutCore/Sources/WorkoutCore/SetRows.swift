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

/// How a set compares with an earlier one: by weight, or by reps when the weight is the same.
public enum SetChange: Equatable, Sendable {
    case weight(Double), reps(Int)

    public var isGain: Bool {
        switch self {
        case .weight(let kg): kg > 0
        case .reps(let n): n > 0
        }
    }
}

/// One set of the exercise being logged.
public struct SetRow: Equatable, Identifiable, Sendable {
    public let number: Int
    public let value: SetValue
    public let saved: SetLog?
    /// The same set last time. nil when there were fewer sets.
    public let last: SetLog?
    /// How much the saved set improved on last time (on its last set, when there were fewer).
    public let gain: SetChange?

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
            let change = saved?.change(from: previous)
            rows.append(SetRow(
                number: number, value: value, saved: saved, last: number <= last.count ? previous : nil, gain: change?.isGain == true ? change : nil))
        }
        return rows
    }
}

extension [SetRow] {
    /// The set to log now: the one picked by hand, else the first that isn't done. nil when all are.
    public func current(picked: Int? = nil) -> SetRow? { first { $0.number == picked } ?? first { !$0.isDone } }
}
