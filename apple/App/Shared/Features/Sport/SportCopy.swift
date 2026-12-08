import Foundation
import HubAPI
import HubCore
import HubDesign

/// The words of the Sport screens (`Sport.xcstrings`, ARCHITECTURE §10).
enum SportCopy {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Sport", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    static var title: String { string("sport.title") }
    static var sessionLogged: String { string("sport.action.logged") }
    static var history: String { string("sport.action.history") }
    static var historyTitle: String { string("sport.history.title") }
    static var addLogged: String { string("sport.history.add") }

    static func sessions(_ count: Int) -> String { string("sport.count.sessions \(count)") }
    static func exercises(_ count: Int) -> String { string("sport.count.exercises \(count)") }
    static func rounds(_ count: Int) -> String { string("sport.count.rounds \(count)") }

    /// "Ajoutée après coup", "Notée par l’assistant", "Séance chronométrée".
    static func source(_ source: LogSource) -> String {
        switch source {
        case .later: string("sport.source.later")
        case .chat: string("sport.source.chat")
        case .timer, .unknown: string("sport.source.timer")
        }
    }

    /// "2/3 tours", "?/3 tours".
    static func roundsFraction(_ circuit: LoggedCircuit) -> String {
        let done = circuit.roundsDoneWasMissing ? "?" : String(circuit.roundsDone)
        return string("sport.log.rounds \(done) \(circuit.roundsPlanned)")
    }

    /// "Séance du 24 nov.", the outbox's name for a queued log.
    static func outboxLabel(_ day: LocalDay) -> String {
        string("sport.outbox.label \(Formatters.dayAndMonth(day, today: HubClock.today(in: .current)))")
    }

    /// The French text of an error of DESIGN §10.
    static func message(for error: APIError, lastSync: Date? = nil) -> String {
        ErrorCopy.message(for: SportErrors.errorCase(error, lastSync: lastSync), now: HubClock.now)
    }
}

/// `HubAPI.APIError` onto the cases `ErrorCopy` words.
enum SportErrors {
    static func errorCase(_ error: APIError, lastSync: Date? = nil) -> ErrorCase {
        switch error {
        case .unauthorized, .notPaired: .unauthorized
        case .notFound: .notFound
        case .changedElsewhere: .changedElsewhere
        case .tooLarge: .tooLarge
        case .invalid(let field, let detail): .invalid(field: field, detail: detail)
        case .rateLimited: .rateLimited
        case .offline: .offline
        // Sport has no third-party upstream: a 502 is the server's own failure.
        case .upstream, .timedOut, .server, .disabled, .transport: .server(lastSync: lastSync)
        default: .unknown
        }
    }
}
