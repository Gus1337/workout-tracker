import Foundation

/// A ready-made exercise that ships with the app. Read-only: adding one creates your own Exercise.
public struct CatalogueEntry: Decodable, Hashable, Identifiable, Sendable {
    /// Permanent: exercises refer to it, so never renumber or remove an entry.
    public let id: String
    public let name: String
    public let equipment: String
    public let primary: String
    /// What Stats counts half a set for, if anything. nil for isolation lifts.
    public let secondary: String?
    /// Every other muscle involved.
    public let also: [String]
    /// Another name it is found by.
    public let alias: String?
    /// An everyday lift: listed and ranked first.
    private let common: Bool?
    public var isCommon: Bool { common ?? false }
}

extension Exercise {
    /// A new exercise of your own, linked to the entry.
    public init(_ entry: CatalogueEntry) {
        self.init(name: entry.name, primaryMuscle: entry.primary, secondaryMuscle: entry.secondary, catalogueId: entry.id)
    }
}

/// All entries, by muscle, everyday lifts first. From github.com/hasaneyldrm/exercises-dataset (MIT,
/// see catalogue-LICENSE.txt), with names cleaned up and muscles corrected.
public struct Catalogue: Sendable {
    public static let shared = Catalogue(entries: load("catalogue"))
    private static let steps: [String: [String]] = load("catalogue-steps")

    public let entries: [CatalogueEntry]
    /// Most used in a gym first.
    public let equipment = [
        "Machine", "Cable", "Dumbbell", "Barbell", "Smith machine", "Bodyweight", "Band", "Kettlebell", "Weighted", "Other",
    ]
    private let byId: [String: CatalogueEntry]
    private let byName: [String: CatalogueEntry]
    private let terms: [String: SearchTerms]

    init(entries: [CatalogueEntry]) {
        self.entries = entries.sorted { a, b in
            if a.primary != b.primary { return muscleOrder(a.primary, b.primary) }
            return a.isCommon == b.isCommon ? a.name.localizedCompare(b.name) == .orderedAscending : a.isCommon
        }
        byId = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        byName = Dictionary(entries.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        terms = byId.mapValues {
            SearchTerms(name: $0.name, aliases: [$0.alias], muscle: $0.primary, extra: $0.also + [$0.equipment], bonus: $0.isCommon ? 25 : 0)
        }
    }

    public subscript(id: String) -> CatalogueEntry? { byId[id] }

    /// Ignores case.
    subscript(named name: String) -> CatalogueEntry? { byName[name.lowercased()] }

    func terms(of entry: CatalogueEntry) -> SearchTerms { terms[entry.id]! }

    /// How to do it, step by step.
    public func steps(of entry: CatalogueEntry) -> [String] { Self.steps[entry.id] ?? [] }

    /// Best match first, or everything in order when the query is empty.
    public func search(_ query: String) -> [CatalogueEntry] { entries.ranked(for: query, by: terms(of:)) }

    /// The files are part of the build and covered by tests, so failing to read them is a bug.
    private static func load<T: Decodable>(_ name: String) -> T {
        do {
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "json")!))
        } catch {
            fatalError("Can't read \(name).json: \(error)")
        }
    }
}
