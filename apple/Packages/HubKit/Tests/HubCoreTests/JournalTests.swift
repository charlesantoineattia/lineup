import Foundation
import Testing
@testable import HubCore

/// Port of `test_the_page_helpers_for_the_journal` (tests/test_meals.py).
@Suite("defaultMoment, localDate, localTime, addDays, gauge")
struct JournalTests {
    @Test func defaultMomentFollowsTheHour() {
        let moments = [(7, 30), (12, 0), (16, 0), (20, 15), (23, 30), (1, 0)].map {
            Moment.likely(at: LocalTime(hour: $0.0, minute: $0.1))
        }
        #expect(moments == [.breakfast, .lunch, .snack, .dinner, .snack, .snack])
    }

    @Test("Edges: 05:00, 10:30, 14:30, 18:30 and 22:30 start the next moment")
    func defaultMomentEdges() {
        let cases: [(String, Moment)] = [
            ("04:59", .snack), ("05:00", .breakfast), ("10:29", .breakfast), ("10:30", .lunch),
            ("14:29", .lunch), ("14:30", .snack), ("18:29", .snack), ("18:30", .dinner),
            ("22:29", .dinner), ("22:30", .snack),
        ]
        for (time, moment) in cases {
            #expect(Moment.likely(at: LocalTime(time)!) == moment, "\(time)")
        }
    }

    @Test func localDateAndTimeUseThePhonesZone() {
        let parts = DateComponents(year: 2026, month: 1, day: 5, hour: 0, minute: 30)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = PlanFixtures.paris
        let halfPastMidnight = calendar.date(from: parts)!
        #expect(LocalDay(halfPastMidnight, in: PlanFixtures.paris).description == "2026-01-05")
        #expect(LocalDay(halfPastMidnight, in: .gmt).description == "2026-01-04")
        let nineOhFive = calendar.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 9, minute: 5))!
        #expect(LocalTime(nineOhFive, in: PlanFixtures.paris).description == "09:05")
        #expect(Moment.likely(at: nineOhFive, in: PlanFixtures.paris) == .breakfast)
    }

    @Test func addDaysCrossesMonthsAndYears() {
        #expect(LocalDay("2026-03-01")!.adding(days: -1).description == "2026-02-28")
        #expect(LocalDay("2026-12-31")!.adding(days: 1).description == "2027-01-01")
        #expect(LocalDay("2028-02-28")!.adding(days: 1).description == "2028-02-29")
        #expect(LocalDay("2026-03-28")!.adding(days: 2).description == "2026-03-30")
        #expect(LocalDay("2026-11-01")!.days(until: LocalDay("2026-11-27")!) == 26)
    }

    @Test func gaugeAgainstTheBand() {
        let band = TargetBand(low: 100, high: 125)
        let under = Gauge(value: 50, band: band)
        #expect(under.fill == 32 && under.bandFrom == 64 && under.bandTo == 80 && under.state == .under)
        #expect(Gauge(value: 110, band: band).state == .within)
        let over = Gauge(value: 400, band: band)
        #expect(over.fill == 100 && over.state == .over)
        #expect(Gauge(value: 100, band: band).state == .within)
        #expect(Gauge(value: 125, band: band).state == .within)
        #expect(Gauge(value: 0, band: band).fill == 0)
        #expect(Gauge(value: 68, band: band).fill == 43.5)
        #expect(under.fillFraction == 0.32)
        #expect(under.bandFraction == 0.64...0.8)
    }

    @Test func gaugeStateWords() {
        #expect(Gauge.State.allCases.map(\.label) == ["sous la cible", "dans la cible", "au-dessus"])
        #expect(Gauge.State.within.rawValue == "in")
    }

    @Test func targetsDecodeFromThePair() {
        struct Targets: Decodable { let proteinG: TargetBand; let kcal: TargetBand }
        let targets = PlanFixtures.decode(#"{"protein_g": [100, 125], "kcal": [1900, 2300]}"#, as: Targets.self)
        #expect(targets.proteinG == TargetBand(low: 100, high: 125))
        #expect(targets.kcal.high == 2300)
        #expect(PlanFixtures.encode(targets.proteinG) == "[100,125]")
    }

    @Test func momentsAndTheirChips() {
        #expect(Moment.allCases.map(\.rawValue) == ["breakfast", "lunch", "snack", "aperitif", "dinner"])
        #expect(Moment.allCases.map(\.label) == ["Petit-déjeuner", "Déjeuner", "Collation", "Apéro", "Dîner"])
        #expect(Moment.allCases.map(\.symbolName) == ["cup.and.saucer", "fork.knife", "carrot", "wineglass", "moon"])
    }

    @Test func anUnknownMomentReadsAsASnack() {
        struct Row: Decodable { let moment: Moment }
        let rows = PlanFixtures.decode(#"[{"moment": "brunch"}, {"moment": "dinner"}]"#, as: [Row].self)
        #expect(rows.map(\.moment) == [.snack, .dinner])
        #expect(PlanFixtures.encode([Moment.aperitif]) == #"["aperitif"]"#)
    }

    @Test("The meal windows: nil between meals, so 03:00 and 16:00 are not inside a meal")
    func mealWindows() {
        let cases: [(String, Moment?)] = [
            ("03:00", nil), ("05:00", .breakfast), ("12:00", .lunch), ("16:00", nil),
            ("18:30", .dinner), ("22:30", nil),
        ]
        for (time, moment) in cases {
            #expect(Moment.window(at: LocalTime(time)!) == moment, "\(time)")
        }
        #expect(Moment.windows.map(\.moment) == [.breakfast, .lunch, .dinner])
    }

    @Test("Spring forward on 2026-03-29 in Paris: 02:30 does not exist and reads 03:30")
    func instantInTheSpringGap() {
        let day = LocalDay("2026-03-29")!
        let gap = day.instant(at: LocalTime("02:30")!, in: PlanFixtures.paris)
        #expect(LocalTime(gap, in: PlanFixtures.paris) == LocalTime("03:30"))
        #expect(gap.ISO8601Format() == "2026-03-29T01:30:00Z")
        #expect(LocalDay(gap, in: PlanFixtures.paris) == day)
        #expect(day.instant(at: LocalTime("01:59")!, in: PlanFixtures.paris).ISO8601Format() == "2026-03-29T00:59:00Z")
        #expect(day.instant(at: LocalTime("03:00")!, in: PlanFixtures.paris).ISO8601Format() == "2026-03-29T01:00:00Z")
    }

    @Test("Fall back on 2026-10-25 in Paris: 02:30 happens twice and takes the first")
    func instantInTheAutumnOverlap() {
        let day = LocalDay("2026-10-25")!
        let twice = day.instant(at: LocalTime("02:30")!, in: PlanFixtures.paris)
        #expect(twice.ISO8601Format() == "2026-10-25T00:30:00Z")
        #expect(LocalTime(twice, in: PlanFixtures.paris) == LocalTime("02:30"))
        #expect(day.instant(at: LocalTime("03:30")!, in: PlanFixtures.paris).ISO8601Format() == "2026-10-25T02:30:00Z")
    }

    @Test("Day arithmetic ignores daylight saving: whole days across 2026-03-29 and 2026-10-25")
    func dayArithmeticAcrossDaylightSaving() {
        #expect(LocalDay("2026-03-01")!.days(until: LocalDay("2026-04-01")!) == 31)
        #expect(LocalDay("2026-03-28")!.days(until: LocalDay("2026-03-30")!) == 2)
        #expect(LocalDay("2026-10-24")!.adding(days: 1).description == "2026-10-25")
        #expect(LocalDay("2026-10-25")!.adding(days: 1).description == "2026-10-26")
        #expect(LocalDay("2026-10-31")!.days(until: LocalDay("2026-10-01")!) == -30)
        #expect(LocalDay("2026-03-29")!.weekStart.description == "2026-03-23")
        #expect(LocalDay("2026-03-30")!.weekStart.description == "2026-03-30")
        #expect(LocalDay("2026-10-25")!.weekStart.description == "2026-10-19")
        #expect(LocalDay("2026-10-19")!.weekDays.map(\.description).last == "2026-10-25")
        let sundayLate = LocalDay("2026-10-25")!.instant(at: LocalTime("23:30")!, in: PlanFixtures.paris)
        #expect(LocalDay(sundayLate, in: PlanFixtures.paris).weekStart.description == "2026-10-19")
    }

    @Test func daysAndTimesParseStrictly() {
        #expect(LocalDay("2026-02-30") == nil)
        #expect(LocalDay("2026-2-3") == nil)
        #expect(LocalDay("hier") == nil)
        #expect(LocalTime("24:00") == nil)
        #expect(LocalTime("9:05")?.description == "09:05")
        #expect(LocalDay("2026-11-23")! < LocalDay("2026-11-24")!)
        #expect(LocalDay("2026-11-23")!.weekdayFromMonday == 0)
        #expect(LocalDay("2026-11-29")!.weekdayFromMonday == 6)
        struct Row: Codable, Equatable { let day: LocalDay; let time: LocalTime }
        let row = PlanFixtures.decode(#"{"day": "2026-11-24", "time": "18:30"}"#, as: Row.self)
        #expect(PlanFixtures.encode(row) == #"{"day":"2026-11-24","time":"18:30"}"#)
    }
}
