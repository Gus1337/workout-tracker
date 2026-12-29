import Foundation

// The one list of exercises: your own, and the catalogue entries you don't have yet.

/// A row of the list. An entry you have a version of has no row of its own: yours stands for it.
public enum LibraryRow: Hashable, Identifiable, Sendable {
    case mine(Exercise)
    case entry(CatalogueEntry)

    public var id: String {
        switch self {
        case .mine(let e): "mine-\(e.id)"
        case .entry(let e): "entry-\(e.id)"
        }
    }

    /// For one of yours the muscle you gave it, also when its entry says something else.
    public var muscle: String {
        switch self {
        case .mine(let e): e.primaryMuscle
        case .entry(let e): e.primary
        }
    }

    public var isMine: Bool { if case .mine = self { true } else { false } }
}

/// What the list is narrowed to. All of it combines.
public struct LibraryFilter: Equatable, Sendable {
    public var muscle: String?
    /// Your exercises with this home gym, and those for any gym. Never entries you don't have: nobody said that gym has them.
    public var gymId: String?
    /// Known from the catalogue only, so exercises without an entry drop out.
    public var equipment: String?
    public var onlyMine = false
    public var includeArchived = false

    public init(muscle: String? = nil, gymId: String? = nil, equipment: String? = nil, onlyMine: Bool = false, includeArchived: Bool = false) {
        self.muscle = muscle
        self.gymId = gymId
        self.equipment = equipment
        self.onlyMine = onlyMine
        self.includeArchived = includeArchived
    }
}

public struct LibraryGroup: Equatable, Identifiable, Sendable {
    public let muscle: String
    /// Yours, then everyday lifts, then the rest.
    public let rows: [LibraryRow]
    /// Yours and the everyday lifts, for when all muscles are listed. A few of the rest if there are hardly any.
    public let short: [LibraryRow]
    public var id: String { muscle }

    init(muscle: String, rows: [LibraryRow]) {
        self.muscle = muscle
        self.rows = rows
        let first = rows.prefix { if case .entry(let e) = $0 { e.isCommon } else { true } }
        short = Array(rows.prefix(max(3, first.count)))
    }
}

func muscleOrder(_ a: String, _ b: String) -> Bool {
    func rank(_ m: String) -> Int { knownMuscles.firstIndex(of: m) ?? .max }
    return (rank(a), a) < (rank(b), b)
}

private func labelOrder(_ a: Exercise, _ b: Exercise) -> Bool { a.label.localizedCompare(b.label) == .orderedAscending }

extension DataView {
    public var gyms: [Gym] { data.gyms.sorted { $0.name.localizedCompare($1.name) == .orderedAscending } }

    public func homeGym(of e: Exercise) -> Gym? { e.gymId.flatMap { gym[$0] } }

    /// Muscles to choose from: the known ones, then any others already in use.
    public var muscles: [String] {
        let used = data.exercises.flatMap { [$0.primaryMuscle, $0.secondaryMuscle ?? ""] }
        return Set(knownMuscles + used).subtracting([""]).sorted(by: muscleOrder)
    }

    /// Catalogue entries you already have a version of.
    public var linkedCatalogueIds: Set<String> { Set(data.exercises.filter { !$0.archived }.compactMap(\.catalogueId)) }

    public func versions(of entry: CatalogueEntry) -> [Exercise] {
        data.exercises.filter { !$0.archived && $0.catalogueId == entry.id }.sorted(by: labelOrder)
    }
}

// MARK: - The list

extension DataView {
    /// The entry an exercise stands for: the one it is linked to, or the one `addFromCatalogue` would link it
    /// to because the names are equal. Never one that is only alike.
    private func entry(of e: Exercise) -> CatalogueEntry? {
        if let id = e.catalogueId { return Catalogue.shared[id] }
        return e.variant.isEmpty ? Catalogue.shared[named: e.name] : nil
    }

    /// The filter without a gym that has been deleted since it was chosen.
    public func valid(_ filter: LibraryFilter) -> LibraryFilter {
        var filter = filter
        filter.gymId = filter.gymId.flatMap { gym[$0]?.id }
        return filter
    }

    /// Everything that passes the filter: yours A–Z, then the entries you don't have, by muscle.
    /// - Parameters:
    ///   - gymId: where you are training. Your exercises there come first, then those for any gym.
    ///   - used: exercises to leave out, together with their entries.
    private func rows(_ filter: LibraryFilter, at gymId: String?, excluding used: Set<String>) -> [LibraryRow] {
        let filter = valid(filter)
        let yours = data.exercises.filter { filter.includeArchived || !$0.archived }
        func place(_ e: Exercise) -> Int { homeGym(of: e) == nil ? 1 : e.gymId == gymId ? 0 : 2 }
        let mine = yours.filter { e in
            !used.contains(e.id) && (filter.muscle == nil || e.primaryMuscle == filter.muscle)
                && (filter.gymId == nil || e.gymId == filter.gymId || homeGym(of: e) == nil)
                && (filter.equipment == nil || entry(of: e)?.equipment == filter.equipment)
        }
        .sorted { a, b in gymId == nil || place(a) == place(b) ? labelOrder(a, b) : place(a) < place(b) }
        if filter.gymId != nil || filter.onlyMine { return mine.map(LibraryRow.mine) }

        let taken = Set((yours + used.compactMap { exercise[$0] }).compactMap { entry(of: $0)?.id })
        let entries = Catalogue.shared.entries.filter {
            !taken.contains($0.id) && (filter.muscle == nil || $0.primary == filter.muscle) && (filter.equipment == nil || $0.equipment == filter.equipment)
        }
        return mine.map(LibraryRow.mine) + entries.map(LibraryRow.entry)
    }

    /// The list by main muscle. See `rows` for the parameters.
    public func library(_ filter: LibraryFilter = .init(), at gymId: String? = nil, excluding used: Set<String> = []) -> [LibraryGroup] {
        Dictionary(grouping: rows(filter, at: gymId, excluding: used), by: \.muscle)
            .map { LibraryGroup(muscle: $0.key, rows: $0.value) }
            .sorted { muscleOrder($0.muscle, $1.muscle) }
    }

    /// The list for a search, best match first. Yours rank above entries that match about as well.
    public func search(_ query: String, _ filter: LibraryFilter = .init(), at gymId: String? = nil, excluding used: Set<String> = []) -> [LibraryRow] {
        rows(filter, at: gymId, excluding: used).ranked(for: query) { row in
            switch row {
            case .mine(let e): terms(e)
            case .entry(let e): Catalogue.shared.terms(of: e)
            }
        }
    }

    /// Muscles there is something for with the rest of the filter. The chosen one stays, so it can be cleared.
    public func libraryMuscles(_ filter: LibraryFilter = .init(), excluding used: Set<String> = []) -> [String] {
        var all = filter
        all.muscle = nil
        return Set(rows(all, at: nil, excluding: used).map(\.muscle) + [filter.muscle].compactMap(\.self)).sorted(by: muscleOrder)
    }

    /// What an exercise is found by, including the name and equipment of its catalogue entry.
    private func terms(_ e: Exercise) -> SearchTerms {
        let entry = entry(of: e)
        return SearchTerms(
            name: e.label, aliases: [entry?.name, entry?.alias], muscle: e.primaryMuscle,
            extra: [e.secondaryMuscle, entry?.equipment, homeGym(of: e)?.name], bonus: 40)
    }

    /// Your exercises by when you last trained them, latest first. Goes by the date of the workout: imported
    /// sets don't have a time of their own.
    public func recentlyUsed(_ count: Int, excluding used: Set<String> = []) -> [(exercise: Exercise, date: Date)] {
        var last: [String: (Date, String)] = [:]
        for set in data.setLogs {
            guard let date = date[set.sessionId] else { continue }
            let time = (date, set.loggedAt ?? "")
            if last[set.exerciseId].map({ $0 < time }) ?? true { last[set.exerciseId] = time }
        }
        return data.exercises.filter { !$0.archived && !used.contains($0.id) && last[$0.id] != nil }
            .sorted { a, b in last[a.id]! == last[b.id]! ? labelOrder(a, b) : last[a.id]! > last[b.id]! }
            .prefix(count).map { ($0, last[$0.id]!.0) }
    }
}

// MARK: - The same lift at another gym

extension DataView {
    /// What to offer when one of yours is picked for a workout at a gym that isn't its home gym: a version for
    /// that gym, so each machine keeps its own history. It is new and not saved yet, or an archived one to
    /// restore. nil when there is nothing to ask, also because you have a version there and picked this one anyway.
    public func versionToSetUp(of e: Exercise, at gymId: String?) -> Exercise? {
        guard let gym = gymId.flatMap({ gym[$0] }), let home = homeGym(of: e), home.id != gym.id else { return nil }
        let there = data.exercises.filter { other in
            other.gymId == gym.id && (e.catalogueId == nil ? other.name.lowercased() == e.name.lowercased() : other.catalogueId == e.catalogueId)
        }
        if there.contains(where: { !$0.archived }) { return nil }
        return there.min(by: labelOrder)
            ?? Exercise(name: e.name, gymId: gym.id, primaryMuscle: e.primaryMuscle, secondaryMuscle: e.secondaryMuscle, catalogueId: e.catalogueId)
    }
}
