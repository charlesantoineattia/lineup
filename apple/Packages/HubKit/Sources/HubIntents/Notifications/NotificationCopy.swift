import Foundation
import HubAPI
import HubCore
import HubDesign

/// The words of the notifications: buttons, the failure notice, outbox labels
/// (`Notifications.xcstrings`, this target's bundle). The app and the extension read them here.
public enum NotificationCopy {
    public static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Notifications", bundle: Bundle.module.inAppLanguage, locale: .hub)
    }

    /// The outbox line of a write sent from a notification: "Fait · Appeler le comptable".
    public static func outboxLabel(_ action: NotificationAction, about title: String) -> String {
        title.isEmpty ? action.title : string("notifications.outbox.label \(action.title) \(title)")
    }

    /// The follow-up notification when an answer from the Lock Screen could not be sent.
    public static var failureTitle: String { string("notifications.failure.title") }

    /// What shows instead of a relayed push from a hub this device is not paired with.
    public static var foreignTitle: String { string("notifications.foreign.title") }
    public static var foreignBody: String { string("notifications.foreign.body") }

    /// The screen's message, except where it points at a screen the notification does not have.
    public static func failureBody(_ error: APIError) -> String {
        switch ErrorCase(notificationError: error) {
        case .changedElsewhere: string("notifications.failure.changed-elsewhere")
        case let other: ErrorCopy.message(for: other)
        }
    }
}

extension ErrorCase {
    /// The copy case of an API error, for a notification, which has no screen to show it on.
    init(notificationError error: APIError) {
        switch error {
        case .unauthorized, .notPaired: self = .unauthorized
        case .notFound: self = .notFound
        case .runsByItself: self = .runsByItself
        case .hostUnreachable: self = .hostUnreachable
        case .hostRefused(let detail): self = .hostRefused(detail: detail)
        case .nameTaken: self = .nameTaken
        case .changedElsewhere: self = .changedElsewhere
        case .tooLarge: self = .tooLarge
        case .invalid(let field, let detail): self = .invalid(field: field, detail: detail)
        case .rateLimited: self = .rateLimited
        case .upstream: self = .upstream(dataFrom: nil)
        case .server, .timedOut: self = .server(lastSync: nil)
        case .offline: self = .offline
        default: self = .unknown
        }
    }
}
