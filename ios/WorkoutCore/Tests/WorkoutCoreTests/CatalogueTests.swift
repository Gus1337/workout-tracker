import Foundation
import Testing
@testable import WorkoutCore

@Suite struct CatalogueTests {
    let catalogue = Catalogue.shared

    @Test func everyEntryIsComplete() {
        #expect(catalogue.entries.count == 1216)
        #expect(Set(catalogue.entries.map { $0.name.lowercased() }).count == catalogue.entries.count)
        #expect(Set(catalogue.entries.map(\.equipment)) == Set(catalogue.equipment))
        for e in catalogue.entries {
            #expect(e.id.wholeMatch(of: /[0-9]{4}/) != nil, "\(e.name): the database only accepts four digits")
            #expect(Set([e.primary] + e.also).isSubset(of: knownMuscles), "\(e.name)")
            #expect(!e.also.contains(e.primary) && (e.secondary == nil || e.also.contains(e.secondary!)), "\(e.name)")
            #expect(!catalogue.steps(of: e).isEmpty, "\(e.name)")
        }
    }

    /// The main muscles from the Mesocycle 35 sheet, for the entries those exercises are linked to.
    @Test func musclesAgreeWithThePlan() {
        let expected = [
            "0576": "Chest", "3563": "Back", "0596": "Chest", "0198": "Back", "0584": "Shoulders", "0592": "Biceps", "0200": "Triceps",
            "0085": "Hamstrings", "0605": "Calves", "0585": "Quads", "0599": "Hamstrings", "1452": "Core", "1299": "Chest",
            "0606": "Back", "0861": "Back", "0313": "Biceps", "0231": "Triceps", "0739": "Quads",
        ]
        for (id, muscle) in expected { #expect(catalogue[id]?.primary == muscle, "\(id)") }
    }

    /// A secondary muscle counts half a set in Stats, so isolation lifts must not have one.
    @Test func isolationLiftsCountForOneMuscle() {
        for id in ["0060", "0313", "0584", "0585", "0596", "0605", "1452"] { #expect(catalogue[id]?.secondary == nil, "\(id)") }
        #expect(catalogue["0025"]?.secondary != nil)
    }

    @Test(arguments: [
        ("bench press", "Barbell bench press"), ("press bench barbell", "Barbell bench press"), ("benchpress", "Barbell bench press"),
        ("rdl", "Barbell romanian deadlift"), ("pull ups", "Pull-up"), ("pullup", "Pull-up"), ("db hammer curl", "Dumbbell hammer curl"),
        ("lever chest press", "Machine chest press"), ("leg press", "Machine 45° leg press"), ("lateral raises", "Dumbbell lateral raise"),
        ("t-bar row", "Machine T-bar row"), ("leg curl machine", "Machine seated leg curl"),
        ("skullcrusher", "Barbell lying triceps extension skull crusher"),
    ])
    func searchFinds(query: String, name: String) {
        #expect(catalogue.search(query).prefix(3).map(\.name).contains(name))
    }

    @Test func searchRules() {
        for query in ["chest", "row", "curl"] { #expect(catalogue.search(query).prefix(3).allSatisfy { $0.isCommon }, "\(query)") }
        #expect(catalogue.search("barbell xylophone").isEmpty)
        #expect(catalogue.search("  ") == catalogue.entries)
    }
}

@MainActor @Suite struct AddFromCatalogueTests {
    let press = Catalogue.shared["0739"]!

    private func store(_ exercises: [Exercise]) async throws -> Store {
        var s = fixture()
        s.exercises += exercises
        let store = try Store(directory: FileManager.default.temporaryDirectory.appending(path: "Catalogue-\(UUID().uuidString)"), backend: FakeBackend(s))
        await store.sync()
        return store
    }

    @Test func createsALinkedExerciseOnce() async throws {
        let store = try await store([])
        let id = try store.addFromCatalogue(press)
        let e = try #require(store.view?.exercise[id])
        #expect(e == Exercise(id: id, name: "Machine 45° leg press", primaryMuscle: "Quads", secondaryMuscle: "Glutes", catalogueId: "0739"))
        #expect(try store.addFromCatalogue(press) == id)
        #expect(store.outbox.count == 1)
        #expect(store.view?.linkedCatalogueIds == ["0739"])
    }

    @Test func keepsYourOwnNameAndMuscles() async throws {
        let mine = Exercise(id: "mine", name: "Plate-Loaded Leg Press", primaryMuscle: "Glutes", catalogueId: "0739")
        let store = try await store([mine])
        #expect(try store.addFromCatalogue(press) == "mine")
        #expect(store.outbox.isEmpty)
        #expect(store.view?.versions(of: press) == [mine])
    }

    @Test func restoresAnArchivedVersionUnlessOneIsInUse() async throws {
        let old = Exercise(id: "old", name: "Old press", archived: true, catalogueId: "0739")
        let alone = try await store([old])
        #expect(try alone.addFromCatalogue(press) == "old")
        #expect(alone.view?.exercise["old"]?.archived == false)
        let both = try await store([old, Exercise(id: "used", name: "New press", catalogueId: "0739")])
        #expect(try both.addFromCatalogue(press) == "used")
    }

    @Test func aVersionForAnotherGymLeavesTheFirstAsItWas() async throws {
        let mine = Exercise(id: "mine", name: "Leg Press", gymId: "n", primaryMuscle: "Quads", catalogueId: "0739")
        let store = try await store([mine])
        try store.saveGym(Gym(id: "n", name: "North"))
        try store.saveGym(Gym(id: "s", name: "South"))
        var version = try #require(store.view?.versionToSetUp(of: mine, at: "s"))
        #expect(throws: ActionError.self) { try store.saveExercise(version) } // the same name needs a variant
        version.variant = "Matrix"
        try store.saveExercise(version)
        #expect(store.view?.exercise["mine"] == mine)
        #expect(store.view?.versions(of: press).map(\.id) == ["mine", version.id])
        #expect(store.view?.versionToSetUp(of: mine, at: "s") == nil)
    }

    @Test func linksYourExerciseOfTheSameName() async throws {
        let store = try await store([Exercise(id: "mine", name: "machine 45° LEG press", primaryMuscle: "Glutes")])
        #expect(try store.addFromCatalogue(press) == "mine")
        #expect(store.view?.exercise["mine"]?.catalogueId == "0739")
        #expect(store.view?.exercise["mine"]?.primaryMuscle == "Glutes")
    }
}

@Suite struct MediaStoreTests {
    /// Counts downloads; fails with `failure` when set.
    actor Server {
        var paths: [String] = []
        var failure: BackendError?
        func fail(_ error: BackendError?) { failure = error }
        func get(_ path: String) async throws(BackendError) -> Data {
            paths.append(path)
            await Task.yield()
            if let failure { throw failure }
            return Data(path.utf8)
        }
    }
    let server = Server()
    let directory = FileManager.default.temporaryDirectory.appending(path: "Media-\(UUID().uuidString)")
    private func media() -> MediaStore { MediaStore(directory: directory) { [server] path async throws(BackendError) in try await server.get(path) } }

    @Test func downloadsOnceAndKeepsItForOffline() async {
        let store = media()
        async let a = store.data(.still, of: "0025")
        async let b = store.data(.still, of: "0025")
        #expect(await [a, b] == [Data("still/0025.jpg".utf8), Data("still/0025.jpg".utf8)])
        await server.fail(.unavailable)
        #expect(await media().data(.still, of: "0025") != nil) // relaunched
        #expect(await media().data(.clip, of: "0025") == nil)
        #expect(await server.paths == ["still/0025.jpg", "clip/0025.gif"])
    }

    @Test func aFailedDownloadIsTriedAgain() async {
        let store = media()
        await server.fail(.unavailable)
        #expect(await store.data(.still, of: "0025") == nil)
        #expect(await store.keepOffline(["0025", "0043"]) == false)
        await server.fail(nil)
        #expect(await store.keepOffline(["0025", "0043"]))
        #expect(await store.data(.still, of: "0025") != nil)
    }

    @Test func aMissingPictureDoesNotStopTheOthers() async {
        await server.fail(.rejected("not found"))
        #expect(await media().keepOffline(["0025", "0043"]))
        #expect(await server.paths.count == 4)
    }

    @Test func signingOutRemovesThem() async {
        let store = media()
        _ = await store.data(.still, of: "0025")
        await store.clear()
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
