import Foundation

// Searching and ordering the exercise library.

public struct MuscleGroup: Equatable, Identifiable, Sendable {
    public let muscle: String
    public var exercises: [Exercise]
    public var id: String { muscle }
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

    /// Muscles your own exercises train as their main one. A chosen muscle stays in the list, so it can be cleared.
    public func libraryMuscles(keeping chosen: String? = nil, includeArchived: Bool = false) -> [String] {
        Set(shown(nil, includeArchived).map(\.primaryMuscle) + [chosen].compactMap(\.self)).sorted(by: muscleOrder)
    }

    /// What an exercise is found by, including the name and equipment of its catalogue entry.
    private func terms(_ e: Exercise) -> SearchTerms {
        let entry = e.catalogueId.flatMap { Catalogue.shared[$0] }
        return SearchTerms(
            name: e.label, aliases: [entry?.name, entry?.alias], muscle: e.primaryMuscle,
            extra: [e.secondaryMuscle, entry?.equipment, homeGym(of: e)?.name])
    }

    private func shown(_ muscle: String?, _ includeArchived: Bool) -> [Exercise] {
        data.exercises.filter { (includeArchived || !$0.archived) && (muscle == nil || $0.primaryMuscle == muscle) }
    }

    /// Your exercises matching a search, best match first.
    public func search(_ query: String, muscle: String? = nil, includeArchived: Bool = false) -> [Exercise] {
        shown(muscle, includeArchived).sorted(by: labelOrder).ranked(for: query, by: terms)
    }

    /// Catalogue entries you already have a version of.
    public var linkedCatalogueIds: Set<String> { Set(data.exercises.filter { !$0.archived }.compactMap(\.catalogueId)) }

    public func versions(of entry: CatalogueEntry) -> [Exercise] {
        data.exercises.filter { !$0.archived && $0.catalogueId == entry.id }.sorted(by: labelOrder)
    }

    /// The library grouped by primary muscle.
    public func library(muscle: String? = nil, includeArchived: Bool = false) -> [MuscleGroup] {
        Dictionary(grouping: shown(muscle, includeArchived), by: \.primaryMuscle)
            .map { MuscleGroup(muscle: $0.key, exercises: $0.value.sorted(by: labelOrder)) }
            .sorted { muscleOrder($0.muscle, $1.muscle) }
    }

    /// Exercises to add to a workout: this gym's machines, then those with no home gym, then other
    /// gyms'; within each, most recently trained first. A search ranks by match before that.
    public func pickable(at gymId: String?, excluding used: Set<String>, matching query: String = "") -> [Exercise] {
        var lastTrained: [String: String] = [:]
        for set in data.setLogs { lastTrained[set.exerciseId] = max(lastTrained[set.exerciseId] ?? "", set.loggedAt ?? "") }
        func group(_ e: Exercise) -> Int { e.gymId == nil ? 1 : e.gymId == gymId ? 0 : 2 }
        return data.exercises.filter { !$0.archived && !used.contains($0.id) }.sorted { a, b in
            if group(a) != group(b) { return group(a) < group(b) }
            let (x, y) = (lastTrained[a.id] ?? "", lastTrained[b.id] ?? "")
            return x == y ? labelOrder(a, b) : x > y
        }
        .ranked(for: query, by: terms)
    }
}
