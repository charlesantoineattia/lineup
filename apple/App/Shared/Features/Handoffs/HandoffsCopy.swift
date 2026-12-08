import Foundation
import HubAPI
import HubCore
import HubDesign
import SwiftUI

/// The words of Handoffs (`Handoffs.xcstrings`), and the French dates both of A11's screens use.
enum HandoffsCopy {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Handoffs", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    static func toast(_ change: HandoffsStore.Change) -> String {
        switch change {
        case .done: string("handoffs.toast.done")
        case .cancel: string("handoffs.toast.canceled")
        case .restore: string("handoffs.toast.restored")
        case .delete: string("handoffs.toast.deleted")
        }
    }

    static func toastSymbol(_ change: HandoffsStore.Change) -> String {
        switch change {
        case .done: "checkmark"
        case .cancel: "xmark"
        case .restore: "arrow.uturn.backward"
        case .delete: "trash"
        }
    }

    /// The line of Réglages › Données for a write waiting in the outbox.
    static func outboxLabel(_ change: HandoffsStore.Change, title: String) -> String {
        switch change {
        case .done: string("handoffs.outbox.done \(title)")
        case .cancel: string("handoffs.outbox.cancel \(title)")
        case .restore: string("handoffs.outbox.restore \(title)")
        case .delete: string("handoffs.outbox.delete \(title)")
        }
    }

    /// The body the server writes for a new note, shown while it waits in the outbox.
    static func body(of new: NewHandoff) -> String {
        var body = "## Goal\n\(new.goal)"
        if let stands = new.whereItStands, !stands.isEmpty { body += "\n\n## Where it stands\n\(stands)" }
        return body + "\n\n## Next steps\n\(new.nextSteps)"
    }

    /// "mac", "windows", and "l'iPhone" for a note written from the app.
    static func machine(_ name: String) -> String {
        name.lowercased() == "iphone" ? string("handoffs.machine.iphone") : name
    }
}

/// French dates of the notes: "aujourd'hui", "demain 8 h 00", "jeu. 27 nov. 8 h 00".
enum NoteDates {
    static var today: LocalDay { LocalDay(HubClock.now, in: .current) }

    static func day(_ day: LocalDay, today: LocalDay = NoteDates.today) -> String {
        switch today.days(until: day) {
        case 0: HandoffsCopy.string("dates.today")
        case 1: HandoffsCopy.string("dates.tomorrow")
        case -1: HandoffsCopy.string("dates.yesterday")
        default: Formatters.shortDay(day, withMonth: true)
        }
    }

    /// `2026-11-27 08:00` → "demain 8 h 00"; a bare day → "demain".
    static func moment(_ text: String?, today: LocalDay = NoteDates.today) -> String? {
        guard let text, let moment = LocalMoment(text) else { return nil }
        let day = day(moment.day, today: today)
        guard let time = moment.time else { return day }
        return HandoffsCopy.string("dates.day_time \(day) \(Formatters.time(time))")
    }

    /// "26 nov. à 13 h 10", for the chips of a detail.
    static func written(_ text: String?, today: LocalDay = NoteDates.today) -> String? {
        guard let text, let moment = LocalMoment(text) else { return nil }
        let day = Formatters.dayAndMonth(moment.day, today: today)
        guard let time = moment.time else { return day }
        return HandoffsCopy.string("dates.date_at \(day) \(Formatters.time(time))")
    }

    static func date(_ text: String?) -> Date? {
        text.flatMap { LocalMoment($0) }?.date(in: .current)
    }
}

/// `APIError` to the cases whose French copy `HubDesign.ErrorCopy` holds (DESIGN §10).
enum NoteErrors {
    static func errorCase(_ error: APIError, dataFrom: Date?) -> ErrorCase {
        switch error {
        case .unauthorized, .notPaired: .unauthorized
        case .notFound: .notFound
        case .runsByItself: .runsByItself
        case .hostUnreachable: .hostUnreachable
        case .hostRefused(let detail): .hostRefused(detail: detail)
        case .nameTaken: .nameTaken
        case .changedElsewhere: .changedElsewhere
        case .tooLarge: .tooLarge
        case .invalid(let field, let detail): .invalid(field: field, detail: detail)
        case .rateLimited: .rateLimited
        case .upstream: .upstream(dataFrom: dataFrom)
        case .offline: .offline
        case .timedOut, .server, .disabled, .transport: .server(lastSync: dataFrom)
        default: .unknown
        }
    }

    /// Whether sending the same write again can succeed, so its failure offers "Réessayer".
    static func isRetryable(_ error: APIError) -> Bool {
        ErrorCopy.isRetryable(errorCase(error, dataFrom: nil))
    }

    /// The failure toast of a write, with "Réessayer" only when a retry can change the outcome.
    @MainActor static func failureToast(_ error: APIError, dataFrom: Date?, retry: @escaping @MainActor () -> Void) -> ToastItem {
        let retryable = isRetryable(error)
        return ToastItem(
            toastMessage(error, dataFrom: dataFrom),
            symbol: "exclamationmark.triangle.fill", symbolColor: .hub.statusAttention,
            actionTitle: retryable ? CommonCopy.retry : nil,
            action: retryable ? retry : nil)
    }

    static func message(_ error: APIError, dataFrom: Date?) -> String {
        ErrorCopy.message(for: errorCase(error, dataFrom: dataFrom), now: HubClock.now)
    }

    /// A failed write: the server's reason when it gave one the person can act on, else
    /// "Échec de l'envoi".
    static func toastMessage(_ error: APIError, dataFrom: Date?) -> String {
        switch error {
        case .notFound, .runsByItself, .changedElsewhere, .tooLarge, .invalid, .rateLimited, .unauthorized:
            message(error, dataFrom: dataFrom)
        default:
            CommonCopy.sendFailed
        }
    }
}
