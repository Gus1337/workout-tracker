import Foundation

// Search over the list of your exercises and the catalogue. Every word typed must match, in any order; the name
// counts most, then the main muscle, then other muscles, equipment and gym.

struct SearchTerms: Sendable {
    /// One name, from each of its words on: "bench press", "press", with and without spaces.
    private struct Name: Sendable {
        let spaced: [String]
        let joined: [String]

        init(_ words: [String]) {
            spaced = words.indices.map { words[$0...].joined(separator: " ") }
            joined = words.indices.map { words[$0...].joined() }
        }
    }

    private let names: [Name]
    private let muscle: [String]
    private let extra: [String]
    private let length: Int
    private let bonus: Int

    /// `aliases` count as much as the name. A `bonus` ranks everyday lifts above rare ones, and yours above both.
    init(name: String, aliases: [String?] = [], muscle: String, extra: [String?] = [], bonus: Int = 0) {
        names = ([name] + aliases.compactMap(\.self)).map { Name($0.searchWords) }
        self.muscle = muscle.searchWords
        self.extra = extra.compactMap(\.self).flatMap(\.searchWords)
        length = name.searchWords.count
        self.bonus = bonus
    }

    /// nil when a word doesn't match. Shorter names score higher: "Barbell curl" before its variations.
    func score(_ query: SearchQuery) -> Int? {
        var total = 0
        for forms in query.words {
            guard let score = forms.enumerated().compactMap({ score($1, typed: $0 == 0) }).max() else { return nil }
            total += score
        }
        return total + bonus - 4 * min(5, max(0, length - query.words.count))
    }

    /// What was typed beats what it may stand for.
    private func score(_ form: String, typed: Bool) -> Int? {
        let bonus = typed ? 5 : 0
        if names.contains(where: { $0.spaced.contains { $0 == form || $0.hasPrefix(form + " ") } }) { return 95 + bonus }
        if names.contains(where: { $0.spaced.contains { $0.hasPrefix(form) } }) { return 75 + bonus }
        // "benchpress" finds "bench press"
        if form.count > 3, names.contains(where: { $0.joined.contains { $0.hasPrefix(form) } }) { return 70 + bonus }
        if muscle.contains(where: { $0.hasPrefix(form) }) { return 60 + bonus }
        if extra.contains(where: { $0.hasPrefix(form) }) { return 30 + bonus }
        return nil
    }
}

struct SearchQuery {
    /// For each word typed: the word itself, its singular, and what it is short for.
    let words: [[String]]

    init(_ text: String) {
        words = text.searchWords.map { word in
            var forms = [word]
            if word.count > 3, ["sses", "xes", "ches", "shes"].contains(where: word.hasSuffix) {
                forms.append(String(word.dropLast(2)))
            } else if word.count > 2, word.hasSuffix("s"), !word.hasSuffix("ss") {
                forms.append(String(word.dropLast()))
            }
            return forms + forms.flatMap { Self.synonyms[$0] ?? [] }
        }
    }

    /// What people type → what the names say.
    private static let synonyms: [String: [String]] = [
        "db": ["dumbbell"], "bb": ["barbell"], "kb": ["kettlebell"], "bw": ["bodyweight"], "tbar": ["t bar"],
        "ohp": ["overhead press", "shoulder press", "military press"], "rdl": ["romanian deadlift"],
        "sldl": ["stiff leg deadlift", "straight leg deadlift"], "bulgarian": ["single leg split squat"], "skullcrusher": ["skull crusher"],
        "lever": ["machine"], "sled": ["machine"], "single": ["one"],
        "pulldown": ["pull down"], "pullup": ["pull up"], "chinup": ["chin up"], "pushup": ["push up"], "situp": ["sit up"],
        "pec": ["chest", "fly"], "deck": ["fly"], "flye": ["fly"], "flies": ["fly"], "lat": ["pulldown", "back"], "delt": ["shoulders"],
        "ham": ["hamstrings"], "hamstring": ["leg curl"], "quadriceps": ["quads"], "calves": ["calf"], "abs": ["core"],
    ]
}

extension Array {
    /// The elements that match, best first. Ties, and everything when the query is empty, keep their order.
    func ranked(for query: String, by terms: (Element) -> SearchTerms) -> [Element] {
        let query = SearchQuery(query)
        if query.words.isEmpty { return self }
        return enumerated()
            .compactMap { i, element in terms(element).score(query).map { (i, element, score: $0) } }
            .sorted { ($1.score, $0.0) < ($0.score, $1.0) }
            .map(\.1)
    }
}

extension String {
    /// "Pull-Up (Kneeling)" → ["pull", "up", "kneeling"]
    fileprivate var searchWords: [String] {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
