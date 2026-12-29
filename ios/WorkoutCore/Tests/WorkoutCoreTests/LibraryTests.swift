import Foundation
import Testing
@testable import WorkoutCore

/// Two gyms, North and South. Entries: 0739 Machine 45° leg press, 0585 Machine leg extension, 0025 Barbell bench press.
private func sample(_ change: (inout Snapshot) -> Void = { _ in }) -> DataView {
    var s = Snapshot()
    s.gyms = [Gym(id: "n", name: "North"), Gym(id: "s", name: "South")]
    s.exercises = [
        Exercise(id: "press-n", name: "Plate-Loaded Leg Press", gymId: "n", primaryMuscle: "Glutes", secondaryMuscle: "Quads", catalogueId: "0739"),
        Exercise(id: "press-s", name: "Leg Press", variant: "Matrix", gymId: "s", primaryMuscle: "Quads", catalogueId: "0739"),
        Exercise(id: "extension", name: "Pin Loaded Leg Extension", variant: "Matrix", gymId: "s", primaryMuscle: "Quads"),
        Exercise(id: "bench", name: "Bench", primaryMuscle: "Chest", catalogueId: "0025"),
        Exercise(id: "old", name: "Old Curl", gymId: "n", archived: true, primaryMuscle: "Biceps", catalogueId: "0868"),
    ]
    change(&s)
    return DataView(utc: s)
}

extension [LibraryRow] {
    fileprivate var mine: [String] { compactMap { if case .mine(let e) = $0 { e.id } else { nil } } }
    fileprivate var entries: Set<String> { Set(compactMap { if case .entry(let e) = $0 { e.id } else { nil } }) }
}

extension DataView {
    fileprivate func all(_ filter: LibraryFilter = .init(), at gymId: String? = nil, excluding used: Set<String> = []) -> [LibraryRow] {
        library(filter, at: gymId, excluding: used).flatMap(\.rows)
    }
}

@Suite struct LibraryTests {
    let v = sample()
    let total = Catalogue.shared.entries.count

    @Test func anEntryYouHaveIsOneRowWithYourOwnNameAndMuscle() {
        let rows = v.all()
        #expect(rows.count == 4 + total - 2) // two versions of the leg press, and a bench press
        #expect(Set(rows.map(\.id)).count == rows.count)
        #expect(rows.entries.isDisjoint(with: ["0739", "0025"]))
        #expect(rows.first { $0.id == "mine-press-n" } == .mine(v.exercise["press-n"]!))
        #expect(v.all(.init(muscle: "Glutes")).mine == ["press-n"] && v.all(.init(muscle: "Quads")).mine == ["press-s", "extension"])
    }

    @Test func anArchivedExerciseGivesItsEntryBack() {
        #expect(!v.all().mine.contains("old") && v.all().entries.contains("0868"))
        let shown = v.all(.init(includeArchived: true))
        #expect(shown.mine.contains("old") && !shown.entries.contains("0868"))
    }

    /// Adding the entry would link the two, so it must not be offered next to yours. Lookalikes stay apart.
    @Test func onlyAnEqualNameCountsAsTheSameLift() {
        #expect(v.all().entries.contains("0585")) // "Pin Loaded Leg Extension" is not linked to it
        let same = Exercise(id: "same", name: "machine LEG extension", primaryMuscle: "Quads")
        var variant = same
        variant.variant = "Matrix"
        #expect(!sample { $0.exercises.append(same) }.all().entries.contains("0585"))
        #expect(sample { $0.exercises.append(variant) }.all().entries.contains("0585"))
        #expect(sample { $0.exercises.append(same) }.all(.init(equipment: "Machine")).mine.contains("same"))
    }

    @Test func aGymShowsItsOwnAndThoseForAnyGymOnly() {
        #expect(v.all(.init(gymId: "s")).map(\.id) == ["mine-bench", "mine-press-s", "mine-extension"])
        #expect(v.all(.init(gymId: "n")).map(\.id) == ["mine-bench", "mine-press-n"])
        #expect(v.search("press", .init(gymId: "s")).map(\.id) == ["mine-bench", "mine-press-s"]) // no entries here either
        #expect(v.search("hack squat", .init(gymId: "s")).isEmpty && !v.search("hack squat").isEmpty)
        #expect(v.all(.init(gymId: "n", includeArchived: true)).mine.contains("old"))
    }

    @Test func aDeletedGymNoLongerFilters() {
        #expect(v.valid(.init(muscle: "Chest", gymId: "gone")) == .init(muscle: "Chest"))
        #expect(v.all(.init(gymId: "gone")).count == v.all().count)
        #expect(sample { $0.gyms.removeFirst() }.all(.init(gymId: "s")).mine.contains("press-n")) // now for any gym
    }

    @Test func filtersCombine() {
        #expect(v.all(.init(onlyMine: true)).map(\.id) == ["mine-bench", "mine-press-s", "mine-extension", "mine-press-n"])
        #expect(v.all(.init(equipment: "Machine", onlyMine: true)).mine == ["press-s", "press-n"]) // the extension has no entry
        let rows = v.all(.init(muscle: "Quads", equipment: "Machine"))
        #expect(rows.mine == ["press-s"] && !rows.entries.isEmpty)
        #expect(rows.entries.allSatisfy { Catalogue.shared[$0]?.primary == "Quads" && Catalogue.shared[$0]?.equipment == "Machine" })
    }

    @Test func onlyMusclesWithSomethingToShowAreOffered() {
        #expect(v.libraryMuscles() == knownMuscles)
        #expect(v.libraryMuscles(.init(gymId: "s")) == ["Chest", "Quads"])
        #expect(v.libraryMuscles(.init(muscle: "Core", gymId: "s")) == ["Chest", "Quads", "Core"]) // chosen before the gym
        #expect(v.libraryMuscles(.init(onlyMine: true, includeArchived: true)) == ["Biceps", "Chest", "Quads", "Glutes"])
    }

    @Test func aMuscleStartsWithYoursThenEverydayLifts() throws {
        let group = try #require(v.library().first { $0.muscle == "Quads" })
        #expect(group.short.mine == ["press-s", "extension"] && group.short.count < group.rows.count)
        #expect(group.short.dropFirst(2).allSatisfy { if case .entry(let e) = $0 { e.isCommon } else { false } })
        #expect(Array(group.rows.prefix(group.short.count)) == group.short)
        for group in v.library(.init(equipment: "Band")) { #expect(group.short.count == min(3, group.rows.count), "\(group.muscle)") }
    }

    @Test func whileTrainingThatGymComesFirst() {
        let v = sample { $0.exercises += [ex("a", "Quads"), Exercise(id: "b", name: "b", gymId: "n", primaryMuscle: "Quads")] }
        #expect(v.all(.init(muscle: "Quads"), at: "s").mine == ["press-s", "extension", "a", "b"])
        #expect(v.all(.init(muscle: "Quads"), at: "n").mine == ["b", "a", "press-s", "extension"])
        #expect(v.all(.init(muscle: "Quads")).mine == ["a", "b", "press-s", "extension"])
    }

    @Test func usedExercisesAreLeftOutWithTheirEntry() {
        #expect(v.all(excluding: ["bench"]).mine == ["press-s", "extension", "press-n"])
        #expect(!v.all(excluding: ["bench"]).entries.contains("0025"))
        #expect(!v.all(excluding: ["old"]).entries.contains("0868")) // archived, but still in the routine
        #expect(v.all(excluding: ["press-n"]).mine.contains("press-s"))
    }

    @Test func recentGoesByTheDateOfTheWorkout() {
        let v = DataView(utc: fixture(
            sessions: [Session(id: "undated")],
            sets: [set("free2", "squat", 100, 5, at: "2026-12-07T10:30:00Z"), set("upper", "press", 60, 8, at: "2026-12-29T10:00:00Z"), set("undated", "press", 60, 8)]))
        #expect(v.recentlyUsed(9).map(\.exercise.id) == ["squat", "bench", "curl", "press"])
        #expect(v.recentlyUsed(9).last?.date == day("2026-12-01") - 2 * 3600)
        #expect(v.recentlyUsed(2, excluding: ["squat"]).map(\.exercise.id) == ["bench", "curl"])
        #expect(sample().recentlyUsed(5).isEmpty)
    }

    // MARK: Search

    @Test(arguments: [
        ("leg press", "press-s"), ("bench press", "bench"), ("bench", "bench"), ("extension", "extension"), ("matrix", "press-s"),
    ])
    func yoursComeFirstWhenTheyMatchAboutAsWell(query: String, first: String) {
        #expect(v.search(query).first?.id == "mine-\(first)")
    }

    @Test func aBetterMatchBeatsYours() {
        #expect(v.search("chest press").first?.isMine == false) // the bench trains the chest, but isn't called that
        #expect(v.search("quads").first?.id != "mine-press-n") // trains them second
    }

    @Test func yourExerciseIsFoundByItsCatalogueNameAndGym() {
        var s = Snapshot()
        s.gyms = [Gym(id: "g", name: "Café Ørestad")]
        s.exercises = [Exercise(id: "fly", name: "Neutral Grip Pec Deck Fly", gymId: "g", catalogueId: "0596")]
        let v = DataView(s)
        for query in ["seated fly", "pec deck", "cafe", "chest fly", "machine"] {
            #expect(v.search(query, .init(onlyMine: true)).map(\.id) == ["mine-fly"], "\(query)")
        }
        #expect(v.search("squat", .init(onlyMine: true)).isEmpty)
        #expect(v.search("  ").count == Catalogue.shared.entries.count)
    }
}

@Suite struct SecondGymTests {
    let v = sample()

    @Test func offersAVersionWithItsOwnIdAndTheSameLink() throws {
        let one = try #require(v.versionToSetUp(of: v.exercise["extension"]!, at: "n"))
        #expect(one == Exercise(id: one.id, name: "Pin Loaded Leg Extension", gymId: "n", primaryMuscle: "Quads"))
        #expect(v.exercise[one.id] == nil)
        let linked = sample { $0.exercises.removeAll { $0.id == "press-s" } }
        let press = try #require(linked.versionToSetUp(of: linked.exercise["press-n"]!, at: "s"))
        #expect(press == Exercise(id: press.id, name: "Plate-Loaded Leg Press", gymId: "s", primaryMuscle: "Glutes", secondaryMuscle: "Quads", catalogueId: "0739"))
    }

    @Test func asksNothingWhenThereIsNoChoiceToMake() {
        #expect(v.versionToSetUp(of: v.exercise["extension"]!, at: "s") == nil) // its home gym
        #expect(v.versionToSetUp(of: v.exercise["extension"]!, at: nil) == nil)
        #expect(v.versionToSetUp(of: v.exercise["extension"]!, at: "gone") == nil)
        #expect(v.versionToSetUp(of: v.exercise["bench"]!, at: "n") == nil) // for any gym
        #expect(v.versionToSetUp(of: v.exercise["press-n"]!, at: "s") == nil) // there is one at South already
    }

    @Test func anArchivedVersionIsOfferedInsteadOfANewOne() {
        let v = sample { $0.exercises[1].archived = true }
        #expect(v.versionToSetUp(of: v.exercise["press-n"]!, at: "s") == v.exercise["press-s"])
        let unlinked = sample { $0.exercises.append(Exercise(id: "x", name: "pin loaded leg extension", gymId: "n", archived: true)) }
        #expect(unlinked.versionToSetUp(of: unlinked.exercise["extension"]!, at: "n")?.id == "x")
    }
}
