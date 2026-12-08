import Foundation
import HubAPI
import HubCore
import HubDesign

/// The words of Portrait and Rêves (`Night.xcstrings`).
enum NightCopy {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Night", locale: .hub)
    }

    static var portraitTitle: String { string("night.portrait.title") }
    static var dreamsTitle: String { string("night.dreams.title") }

    /// « lun. 25 nov. »
    static func day(_ day: LocalDay) -> String { Formatters.shortDay(day, withMonth: true) }

    /// « 80 % »
    static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(.hub))
    }

    /// « mer. 26 nov. à 08:05 »
    static func moment(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute().locale(.hub))
    }

    /// Kept or dropped, in the gender of what was answered (a dream, an idea).
    static func answered(_ answer: NightAnswer?, feminine: Bool) -> String? {
        switch answer {
        case .kept: string(feminine ? "night.answer.kept.f" : "night.answer.kept.m")
        case .dropped: string(feminine ? "night.answer.dropped.f" : "night.answer.dropped.m")
        case .unknown, nil: nil
        }
    }

    /// What a failure of these screens says: the refusals the hub words itself first, then
    /// the screens of the assistant's own messages.
    @MainActor static func message(_ error: APIError, off: String) -> String? {
        switch error {
        case .changedElsewhere: string("night.error.changed")
        case .server(409, "nothing_waiting"?, _): string("night.error.nothing_waiting")
        case .server(409, "answered"?, _): string("night.error.answered")
        case .server(409, "not_set_up"?, _): string("night.error.no_memory")
        case .invalid: string("night.error.invalid")
        default: AssistantErrorRow.message(error, off: off)
        }
    }
}
