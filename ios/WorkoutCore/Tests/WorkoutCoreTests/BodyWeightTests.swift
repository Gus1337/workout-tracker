import Foundation
import Testing
@testable import WorkoutCore

@Suite struct BodyWeightTests {
    let now = day("2026-12-24") // a Thursday; the 12 weeks start on Monday 5 October

    private func reading(_ date: String, _ kg: Double, hour: Double = 0) -> WeightReading {
        WeightReading(date: day(date) + hour * 3600, kg: kg, source: "Scale", isOwn: false)
    }

    private func history(_ readings: WeightReading...) -> WeightHistory { WeightHistory(readings, calendar: utc) }

    @Test func averagesReadingsOfTheSameDay() {
        let h = history(reading("2026-12-24", 81, hour: 8), reading("2026-12-24", 79, hour: -5))
        #expect(h.days == [WeightDay(date: utc.startOfDay(for: now), kg: 80, average: 80)])
        #expect(h.latest?.kg == 81)
        #expect(h.readings.map(\.kg) == [81, 79])
    }

    @Test func averageCoversSevenDays() {
        let h = history(reading("2026-12-08", 90), reading("2026-12-01", 100), reading("2026-12-07", 80))
        // 1 Dec is within the seven days up to the 7th, but not up to the 8th.
        #expect(h.days.map(\.kg) == [100, 80, 90])
        #expect(h.days.map(\.average) == [100, 90, 85])
    }

    @Test func sparseReadingsAreTheirOwnAverage() {
        let h = history(reading("2026-11-01", 82), reading("2026-12-01", 80))
        #expect(h.days.map(\.average) == [82, 80])
        #expect(h.days.change == -2)
    }

    @Test func changeNeedsTwoDays() {
        #expect(history().days.change == nil)
        #expect(history(reading("2026-12-24", 80), reading("2026-12-24", 81, hour: 1)).days.change == nil)
    }

    @Test func recentRangeStartsOnItsMonday() {
        let h = history(reading("2026-10-04", 90), reading("2026-10-05", 80), reading("2026-12-24", 79))
        #expect(h.days(over: .recent, at: now).map(\.kg) == [80, 79])
        // The Sunday before still counts toward the first average.
        #expect(h.days(over: .recent, at: now).first?.average == 85)
        #expect(h.readings(over: .recent, at: now).map(\.kg) == [79, 80])
        #expect(h.days(over: .allTime, at: now).count == 3)
        #expect(h.readings(over: .allTime, at: now).count == 3)
    }

    @Test func daysFollowTheTimeZone() {
        var tokyo = utc
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // 20:00 and 08:00 UTC are both 24 Dec in one zone, but not in the other.
        let readings = [reading("2026-12-24", 80, hour: 8), reading("2026-12-24", 81, hour: -4)]
        #expect(WeightHistory(readings, calendar: utc).days.count == 1)
        #expect(WeightHistory(readings, calendar: tokyo).days.count == 2)
    }

    @Test func suggestsTheLatestWeightInSteps() {
        #expect(history().suggestedKg == nil)
        #expect(history(reading("2026-12-23", 90), reading("2026-12-24", 78.349)).suggestedKg == 78.3)
    }

    @Test func formatsWithOneDecimal() {
        #expect(Format.bodyKg(78) == "78.0")
        #expect(Format.bodyKg(78.35) == "78.4")
        #expect(Format.bodyKg(100.04) == "100.0")
    }
}
