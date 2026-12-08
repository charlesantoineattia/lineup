import Foundation
import HubCore
import HubDesign

/// The words of Aujourd'hui and `PersoHero` (`Today.xcstrings`). The sentence and the reason
/// phrases come from `HubCore`, shared with the widgets and the menu bar.
enum TodayCopy {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Today", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    static var title: String { string("today.title") }
    static var refresh: String { string("today.action.refresh") }
    static var compose: String { string("today.action.compose") }
    static var settings: String { string("today.action.settings") }

    /// A section's header, and its name in "Réorganiser les sections".
    static func sectionName(_ section: TodayLayout.Section) -> String {
        switch section {
        case .running: string("today.section.running")
        case .hero: string("today.section.hero")
        case .attention: string("today.section.attention")
        case .news: string("today.section.news")
        case .sinceYesterday: string("today.section.since_yesterday")
        case .today: string("today.section.today")
        case .resume: string("today.section.resume")
        case .ready: string("today.section.ready")
        }
    }
}
