import Foundation

// What to train when. Only the setup is stored; what is done, missed or next follows from the
// logged workouts, so correcting one of them corrects the schedule too.

/// One day of the current week.
public struct ScheduledDay: Equatable, Identifiable, Sendable {
    public let date: Date
    /// nil for a rest day, and always nil in a rotation.
    public let routine: Routine?
    /// The workout that ticks off the routine. It can be from another day of the week.
    public var doneBy: Session?
    /// What was trained on this day, oldest first.
    public let workouts: [Session]
    public let isToday: Bool
    public let isPast: Bool

    public var id: Date { date }
    public var trained: Bool { !workouts.isEmpty }
    /// Not done on its day. It can still be done later in the week.
    public var isMissed: Bool { isPast && routine != nil && doneBy == nil }
}

/// The loop, with the round in progress.
public struct Rotation: Equatable, Sendable {
    public struct Place: Equatable, Identifiable, Sendable {
        public let entry: ScheduleEntry
        /// nil for a rest day.
        public let routine: Routine?
        /// Which workout of the round it is, from 1. nil for a rest day.
        public let number: Int?
        /// The workout that ticks off this place in the current round.
        public var doneBy: Session?

        public var id: String { entry.id }
    }

    public var places: [Place]
    /// Workouts before this don't count toward the round. nil: they all do.
    var roundStart: Date?
    /// The latest workout that ticked off a place, in this round or the one before.
    var latest: Session?

    /// The place that is up. nil without any routines.
    public var next: Int? { places.firstIndex { $0.routine != nil && $0.doneBy == nil } }

    /// Rest days between the workout before the next place and the next place.
    var restBeforeNext: Int {
        guard let next else { return 0 }
        return (1..<places.count).prefix { places[(next - $0 + places.count) % places.count].routine == nil }.count
    }
}

/// What Today suggests.
public enum UpNext: Equatable, Sendable {
    public struct Workout: Equatable, Sendable {
        public let routine: Routine
        /// When it is planned. nil in a rotation without rest days: whenever you train next.
        public var date: Date?
    }

    /// Nothing is scheduled.
    case nothing
    case train(Routine)
    case rest(then: Workout?)
    /// Today's workout is done.
    case trained(then: Workout?)

    /// The routine to do next, today or later.
    public var routine: Routine? {
        switch self {
        case .nothing: nil
        case .train(let routine): routine
        case .rest(let then), .trained(let then): then?.routine
        }
    }
}

public struct WeekProgress: Equatable, Sendable {
    public var done = 0
    /// 0 when nothing is scheduled.
    public var planned = 0
    /// Workouts outside the schedule.
    public var extra = 0

    /// Workouts to go. A rotation can have more done than planned.
    public var left: Int { max(0, planned - done) }
}

/// The week as Today shows it: every day with what there is to do or see on it.
public struct WeekOverview: Equatable, Sendable {
    public struct Day: Equatable, Identifiable, Sendable {
        public let plan: ScheduledDay
        /// Empty when there is nothing to show. Never empty for today.
        public let items: [DayItem]

        public var id: Date { plan.id }
        public var isDone: Bool { plan.doneBy != nil || plan.trained }
    }

    public let days: [Day]
    public let progress: WeekProgress
    /// The workout in progress. It isn't counted in `days` or `progress` until it is finished.
    public let open: Session?
    /// What comes after today, on a rest day or when today is done.
    public let next: UpNext.Workout?

    /// A forgotten freestyle workout stays open for good, so it can't hold up the schedule.
    public var canStart: Bool { open?.isFreestyle ?? true }
}

public enum DayItem: Equatable, Sendable {
    case done(Session)
    case resume(Session)
    /// Planned and not done yet: missed, up now, or for later in the week.
    case start(Routine)
    case rest
    /// Nothing is scheduled at all.
    case nothing
}

extension DataView {
    public var scheduleMode: ScheduleMode { data.settings?.scheduleMode ?? .week }
    public var workoutsPerWeek: Int { data.settings?.rotationPerWeek ?? 4 }
    var rotationSince: Date? { data.settings?.rotationSince.flatMap(Timestamp.date) }

    private func active(_ id: String?) -> Routine? { id.flatMap { routine[$0] }.flatMap { $0.archived ? nil : $0 } }

    /// The routines scheduled now, once per place they have.
    public var scheduledRoutines: [Routine] {
        switch scheduleMode {
        case .week: weekPlan.sorted { $0.key < $1.key }.map(\.value)
        case .rotation: rotationEntries.compactMap { active($0.routineId) }
        }
    }

    // MARK: Fixed week

    /// The routine of each weekday, 1 = Monday. Rest days are left out.
    public var weekPlan: [Int: Routine] {
        // In id order, so every device picks the same one of two entries for the same day.
        let entries = data.schedule.filter { $0.kind == .week }.sorted { $0.id < $1.id }
        return Dictionary(entries.compactMap { e in active(e.routineId).map { (e.position, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    /// Monday to Sunday of the week `now` is in. `open` is a workout that shouldn't count yet.
    public func days(inWeekOf now: Date, without open: Session? = nil) -> [ScheduledDay] {
        let plan = scheduleMode == .week ? weekPlan : [:]
        let monday = weekStart(now), today = calendar.startOfDay(for: now)
        let sessions = trained(inWeekOf: now).filter { $0.id != open?.id }
        var days = (0..<7).map { i in
            let date = calendar.date(byAdding: .day, value: i, to: monday)!
            return ScheduledDay(
                date: date, routine: plan[i + 1], workouts: sessions.filter { calendar.isDate(self.date[$0.id]!, inSameDayAs: date) },
                isToday: date == today, isPast: date < today)
        }
        // A workout ticks off its own day first, then the earliest day its routine is still open.
        var others: [Session] = []
        for s in sessions {
            let i = weekday(date[s.id]!) - 1
            if days[i].routine != nil, days[i].routine?.id == s.routineId, days[i].doneBy == nil { days[i].doneBy = s } else { others.append(s) }
        }
        for s in others where s.routineId != nil {
            if let i = days.firstIndex(where: { $0.routine?.id == s.routineId && $0.doneBy == nil }) { days[i].doneBy = s }
        }
        return days
    }

    // MARK: Rotation

    /// The stored loop, without archived routines.
    var rotationEntries: [ScheduleEntry] {
        data.schedule.filter { $0.kind == .rotation && ($0.routineId == nil || active($0.routineId) != nil) }
            .sorted { ($0.position, $0.id) < ($1.position, $1.id) }
    }

    /// Each workout ticks off the first open place with its routine; other workouts are extra. When
    /// every routine is done, the next round starts.
    public var rotation: Rotation {
        var count = 0
        let empty = rotationEntries.map { entry in
            let routine = active(entry.routineId)
            if routine != nil { count += 1 }
            return Rotation.Place(entry: entry, routine: routine, number: routine == nil ? nil : count)
        }
        var rotation = Rotation(places: empty, roundStart: rotationSince)
        guard rotation.next != nil else { return rotation }
        for s in trained {
            guard let id = s.routineId, let date = date[s.id], date >= rotationSince ?? .distantPast,
                  let i = rotation.places.firstIndex(where: { $0.routine?.id == id && $0.doneBy == nil }) else { continue }
            rotation.places[i].doneBy = s
            rotation.latest = s
            if rotation.next == nil {
                rotation.places = empty
                rotation.roundStart = date.addingTimeInterval(1)
            }
        }
        return rotation
    }

    /// Which workouts of the round are this routine: it can have more than one place.
    public func rotationNumbers(of routineId: String) -> [Int] { rotation.places.filter { $0.routine?.id == routineId }.compactMap(\.number) }

    // MARK: Today

    public func upNext(at now: Date) -> UpNext {
        switch scheduleMode {
        case .week: upNextInWeek(now)
        case .rotation: upNextInRotation(now)
        }
    }

    private func upNextInWeek(_ now: Date) -> UpNext {
        let plan = weekPlan
        guard let first = plan.keys.min() else { return .nothing }
        let days = days(inWeekOf: now)
        guard let today = days.first(where: \.isToday) else { return .nothing }
        if let routine = today.routine, today.doneBy == nil { return .train(routine) }
        let later = days.first { !$0.isPast && !$0.isToday && $0.routine != nil && $0.doneBy == nil }
        let next = UpNext.Workout(
            routine: later?.routine ?? plan[first]!,
            date: later?.date ?? calendar.date(byAdding: .day, value: 6 + first, to: days[0].date))
        return today.trained ? .trained(then: next) : .rest(then: next)
    }

    private func upNextInRotation(_ now: Date) -> UpNext {
        let rotation = rotation
        guard let i = rotation.next, let routine = rotation.places[i].routine else { return .nothing }
        guard let last = rotation.latest.flatMap({ date[$0.id] }) else { return .train(routine) }
        let rest = rotation.restBeforeNext
        let lastDay = calendar.startOfDay(for: last)
        let passed = calendar.dateComponents([.day], from: lastDay, to: calendar.startOfDay(for: now)).day ?? 0
        let next = UpNext.Workout(routine: routine, date: rest > 0 ? calendar.date(byAdding: .day, value: rest + 1, to: lastDay) : nil)
        if passed <= 0 { return .trained(then: next) }
        return passed <= rest ? .rest(then: next) : .train(routine)
    }

    public func weekOverview(at now: Date) -> WeekOverview {
        let open = openWorkout(at: now), upNext = upNext(at: now)
        let next: UpNext.Workout? = switch upNext {
        case .rest(let then), .trained(let then): then
        case .nothing, .train: nil
        }
        return WeekOverview(
            days: days(inWeekOf: now, without: open).map { WeekOverview.Day(plan: $0, items: items(on: $0, open: open, upNext: upNext)) },
            progress: progress(inWeekOf: now, without: open), open: open, next: open == nil ? next : nil)
    }

    private func items(on day: ScheduledDay, open: Session?, upNext: UpNext) -> [DayItem] {
        // The workout that ticked off the routine can be from another day.
        let elsewhere = day.doneBy.flatMap { s in day.workouts.contains { $0.id == s.id } ? nil : s }
        var items = (day.workouts + [elsewhere].compactMap(\.self)).map(DayItem.done)
        guard day.isToday else {
            if let routine = day.routine, day.doneBy == nil { items.append(.start(routine)) }
            return items
        }
        if let open {
            items.append(.resume(open))
            if !open.isFreestyle { return items } // what comes after it can wait
        }
        switch upNext {
        case .train(let routine): items.append(.start(routine))
        case .rest, .trained: if items.isEmpty { items.append(.rest) }
        case .nothing: if items.isEmpty { items.append(.nothing) }
        }
        return items
    }

    /// The main muscles of a routine's exercises, in the order they come up.
    public func muscles(of routineId: String) -> [String] {
        var seen = Set<String>()
        return exercises(of: routineId).compactMap { exercise[$0.exerciseId]?.primaryMuscle }.filter { seen.insert($0).inserted }
    }

    /// How far along the week is. In a rotation any routine counts; in a fixed week, the ones planned.
    /// `open` is a workout that shouldn't count yet.
    public func progress(inWeekOf now: Date, without open: Session? = nil) -> WeekProgress {
        let sessions = trained(inWeekOf: now).filter { $0.id != open?.id }
        switch scheduleMode {
        case .week:
            let days = days(inWeekOf: now, without: open)
            let done = days.filter { $0.doneBy != nil }.count
            return WeekProgress(done: done, planned: days.filter { $0.routine != nil }.count, extra: sessions.count - done)
        case .rotation:
            let done = sessions.filter { !$0.isFreestyle }.count
            return WeekProgress(done: done, planned: rotation.next == nil ? 0 : workoutsPerWeek, extra: sessions.count - done)
        }
    }
}
