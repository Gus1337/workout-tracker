import Foundation
import Testing
@testable import WorkoutCore

/// Ported from src/lib/selectors.test.ts, plus the slot cases it didn't cover.
@Suite struct DataViewTests {
    let v = DataView(fixture())
    var meso: Mesocycle { v.data.mesocycles[0] }

    @Test func nextSlotIgnoresFreestyleEvenInALaterWeek() {
        let v = DataView(fixture(
            sessions: [Session(id: "freeW3", mesocycleId: "m1", week: 3, startedAt: "2026-12-06T10:00:00Z")],
            sets: [set("freeW3", "curl", 22.5, 8)]))
        #expect(v.nextSlot?.day.id == "d2")
        #expect(v.nextSlot?.week == 1)
    }

    @Test func slotsBeforeTheLatestSessionAreSkipped() {
        let v = DataView(fixture(sessions: [Session(id: "w2", mesocycleId: "m1", workoutDayId: "d2", week: 2)], sets: [set("w2", "bench", 90, 5)]))
        let (d1, d2) = (v.day["d1"]!, v.day["d2"]!)
        #expect(v.state(of: d1, week: 1, in: meso) == .done)
        #expect(v.state(of: d2, week: 1, in: meso) == .skipped)
        #expect(v.state(of: d1, week: 3, in: meso) == .next)
        #expect(v.state(of: d2, week: 3, in: meso) == .upcoming)
        #expect(v.currentWeek(of: meso) == 3)
    }

    @Test func aCompleteMesocycleHasNoNextSlot() {
        let v = DataView(fixture(sessions: [Session(id: "end", mesocycleId: "m1", workoutDayId: "d2", week: 4)], sets: [set("end", "bench", 90, 5)]))
        #expect(v.nextSlot == nil)
        #expect(v.currentWeek(of: meso) == 4)
    }

    @Test func aSessionWithoutSetsDoesNotCount() {
        let v = DataView(fixture(sessions: [Session(id: "empty", mesocycleId: "m1", workoutDayId: "d2", week: 1)]))
        #expect(v.nextSlot?.day.id == "d2")
    }

    @Test func lastSetsIsTheMostRecentlyStartedSession() {
        #expect(v.lastSets("bench").map(\.weightKg) == [105])
        #expect(v.lastSets("bench", excluding: "freeSolo").map(\.weightKg) == [102.5])
    }

    @Test func importedSessionsRankBeforeAnythingLogged() {
        let v = DataView(fixture(sessions: [Session(id: "imported", mesocycleId: "m1", workoutDayId: "d2", week: 4)], sets: [set("imported", "bench", 80, 10)]))
        #expect(v.lastSets("bench").first?.weightKg == 105)
    }

    @Test func progressBucketsFreestyleByWeekOrOnItsOwn() {
        let tops = v.lifetimeTops("bench")
        #expect(tops.map(\.mesocycle?.id) == ["m1", nil])
        #expect(tops.map(\.week) == [1, nil])
        #expect(tops.map(\.top.weightKg) == [102.5, 105]) // planned 100 and freestyle 102.5 share week 1
        #expect(tops.map(\.at) == ["2026-12-01T10:00:00Z", "2026-12-05T10:00:00Z"])
        #expect(tops.allTimeBest?.top.weightKg == 105)
        #expect(tops.weightChange == 2.5)
    }

    @Test func mesocycleProgressLeavesOutUnattachedSessions() {
        #expect(v.weeklyTops("bench", in: "m1").map(\.week) == [1])
        #expect(v.bestPerMesocycle("bench").map(\.top.weightKg) == [102.5])
        #expect(v.lifetimeTops("curl").map(\.top.weightKg) == [20])
    }

    @Test func volumeCountsFreestyleSetsTowardTheirWeek() {
        #expect(Set(v.sessions(in: "m1", week: 1).map(\.id)) == ["freeMeso", "planned"])
        #expect(v.volume(of: meso, week: 1) == [
            MuscleVolume(muscle: "Biceps", logged: 1, planned: 0),
            MuscleVolume(muscle: "Chest", logged: 2, planned: 3),
        ])
    }

    @Test func statsListsThePlanThenFreestyleExercises() {
        #expect(v.statsExercises(for: meso, over: .mesocycle).map(\.id) == ["bench", "curl"])
        #expect(v.statsExercises(for: meso, over: .lifetime).map(\.id) == ["bench", "curl"])
    }

    @Test func entriesAreOrderedDeduplicatedAndIncludeSetOnlyExercises() {
        let v = DataView(fixture(rows: [
            SessionExercise(id: "r1", sessionId: "freeMeso", exerciseId: "press", position: 2),
            SessionExercise(id: "r2", sessionId: "freeMeso", exerciseId: "curl", position: 1),
            SessionExercise(id: "r3", sessionId: "freeMeso", exerciseId: "curl", position: 3), // added on another device
        ]))
        #expect(v.entries(of: "freeMeso").map(\.exerciseId) == ["curl", "press", "bench"])
    }

    @Test func openFreestyleIsTheLatestUnfinishedOneNeverPlanned() {
        let v = DataView(fixture(sessions: [
            Session(id: "openOld", startedAt: "2026-12-06T10:00:00Z"),
            Session(id: "openNew", startedAt: "2026-12-07T10:00:00Z"),
            Session(id: "plannedOpen", mesocycleId: "m1", workoutDayId: "d2", week: 1, startedAt: "2026-12-08T10:00:00Z"),
        ]))
        #expect(v.openFreestyle?.id == "openNew")
        #expect(self.v.openFreestyle == nil)
    }
}
