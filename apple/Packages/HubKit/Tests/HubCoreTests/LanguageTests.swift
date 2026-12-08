import Foundation
import Testing
@testable import HubCore

/// The app's language (ARCHITECTURE §11): the tests speak French unless a language is pinned.
@Suite("Language")
struct LanguageTests {
    let today = LocalDay(year: 2026, month: 11, day: 26)

    @Test("A test process speaks French, a pinned task speaks its language")
    func pinned() {
        #expect(HubLanguage.current == "fr")
        #expect(HubLanguage.locale.identifier == "fr_FR")
        HubLanguage.$pinned.withValue("en") {
            #expect(HubLanguage.current == "en")
            #expect(HubLanguage.locale.identifier == "en_US")
            #expect(!HubLanguage.isFrench)
        }
    }

    @Test("Days, nights and weeks read in English")
    func days() {
        HubLanguage.$pinned.withValue("en") {
            #expect(Formatters.dayTitle(today, today: today) == "Today")
            #expect(Formatters.dayTitle(today.adding(days: -1), today: today) == "Yesterday")
            #expect(Formatters.dayTitle(LocalDay(year: 2026, month: 11, day: 24), today: today) == "Tuesday, November 24")
            #expect(Formatters.weekTitle(today.weekStart, today: today) == "This week")
            #expect(Formatters.dayAndMonth(LocalDay(year: 2026, month: 11, day: 17)) == "Nov 17")
        }
    }

    @Test("Clock times follow the platform outside French")
    func times() {
        let time = LocalTime(hour: 18, minute: 30)
        #expect(Formatters.time(time).replacingOccurrences(of: "\u{00A0}", with: " ") == "18 h 30")
        HubLanguage.$pinned.withValue("en") {
            #expect(Formatters.time(time) == "6:30\u{202F}PM")
            #expect(TodayText.time(LocalTime(hour: 9, minute: 0)) == "9:00\u{202F}AM")
        }
    }

    @Test("Durations read in English")
    func durations() {
        HubLanguage.$pinned.withValue("en") {
            #expect(!Formatters.duration(45).isEmpty)
            #expect(Formatters.duration(45).contains("45"))
            #expect(Formatters.duration(3600) != Formatters.duration(3660))
        }
    }

    @Test("The assistant's name after a word")
    func assistantName() {
        #expect(AssistantName.of("Alma") == "d’Alma")
        #expect(AssistantName.that("Sam") == "que Sam")
        HubLanguage.$pinned.withValue("en") {
            #expect(AssistantName.of("Alma") == "Alma’s")
            #expect(AssistantName.that("Alma") == "Alma")
        }
    }

    @Test("Spanish and Chinese read their own words and formats", arguments: [
        ("es", "Hoy", "Esta semana", "es"),
        ("zh-Hans", "今天", "本周", "zh"),
    ])
    func spanishAndChinese(language: String, today: String, week: String, code: String) {
        HubLanguage.$pinned.withValue(language) {
            #expect(Formatters.dayTitle(self.today, today: self.today) == today)
            #expect(Formatters.weekTitle(self.today.weekStart, today: self.today) == week)
            #expect(HubLanguage.code == code)
            #expect(AssistantName.of("Alma") == "Alma")
            #expect(Formatters.time(LocalTime(hour: 18, minute: 30)).contains("30"))
            #expect(!Formatters.time(LocalTime(hour: 18, minute: 30)).contains(" h "))
        }
    }

    @Test("Device language codes reduce to the catalogs' names")
    func base() {
        #expect(HubLanguage.base("en-GB") == "en")
        #expect(HubLanguage.base("fr-CA") == "fr")
        #expect(HubLanguage.base("zh-Hans") == "zh-Hans")
    }
}
