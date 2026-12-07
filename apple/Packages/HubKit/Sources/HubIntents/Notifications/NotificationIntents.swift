import AppIntents
import Foundation
import HubAPI
import HubCore

// The intents behind the notification buttons that answer without opening the app
// (ARCHITECTURE §8: Fait, Acquitter, Répondre…). The app's notification delegate runs them;
// they stay out of Shortcuts and Spotlight, where A19's intents speak for the same actions.

/// "Fait" or "Fait pour aujourd'hui" on a due reminder.
public struct CompleteReminderFromNotificationIntent: AppIntent {
    public static let title = LocalizedStringResource(
        "notifications.intent.reminder-done", defaultValue: "Marquer le rappel comme fait", table: "Notifications")
    public static let isDiscoverable = false

    @Parameter(title: LocalizedStringResource("notifications.intent.reminder", defaultValue: "Rappel", table: "Notifications"))
    public var reminderID: String

    @Parameter(title: LocalizedStringResource("notifications.intent.title", defaultValue: "Titre", table: "Notifications"))
    public var title: String

    public init() {}

    public init(reminderID: String, title: String) {
        self.reminderID = reminderID
        self.title = title
    }

    public func perform() async throws -> some IntentResult {
        try await NotificationActionContext.perform(.done, payload: .item(.reminderDue, reminderID), title: title)
        return .result()
    }
}

/// "Dans 1 h" or "Demain" on a due reminder.
public struct SnoozeReminderFromNotificationIntent: AppIntent {
    public enum ReminderDelay: String, AppEnum {
        case inAnHour
        case tomorrow

        public static let typeDisplayRepresentation = TypeDisplayRepresentation(
            name: LocalizedStringResource("notifications.intent.delay", defaultValue: "Report", table: "Notifications"))
        public static let caseDisplayRepresentations: [ReminderDelay: DisplayRepresentation] = [
            .inAnHour: DisplayRepresentation(
                title: LocalizedStringResource("notifications.action.in-an-hour", defaultValue: "Dans 1 h", table: "Notifications")),
            .tomorrow: DisplayRepresentation(
                title: LocalizedStringResource("notifications.action.tomorrow", defaultValue: "Demain", table: "Notifications")),
        ]

        var action: NotificationAction { self == .inAnHour ? .inAnHour : .tomorrow }
    }

    public static let title = LocalizedStringResource(
        "notifications.intent.reminder-snooze", defaultValue: "Reporter le rappel", table: "Notifications")
    public static let isDiscoverable = false

    @Parameter(title: LocalizedStringResource("notifications.intent.reminder", defaultValue: "Rappel", table: "Notifications"))
    public var reminderID: String

    @Parameter(title: LocalizedStringResource("notifications.intent.delay", defaultValue: "Report", table: "Notifications"))
    public var delay: ReminderDelay

    @Parameter(title: LocalizedStringResource("notifications.intent.title", defaultValue: "Titre", table: "Notifications"))
    public var title: String

    public init() {}

    public init(reminderID: String, delay: ReminderDelay, title: String) {
        self.reminderID = reminderID
        self.delay = delay
        self.title = title
    }

    public func perform() async throws -> some IntentResult {
        try await NotificationActionContext.perform(delay.action, payload: .item(.reminderDue, reminderID), title: title)
        return .result()
    }
}

/// "Acquitter" or "Reporter à demain" on a PR, "Acquitter" on a failed pipeline.
public struct AcknowledgeFromNotificationIntent: AppIntent {
    public enum AcknowledgedItem: String, AppEnum {
        case pullRequest
        case pullRequestUntilTomorrow
        case run

        public static let typeDisplayRepresentation = TypeDisplayRepresentation(
            name: LocalizedStringResource("notifications.intent.item", defaultValue: "Élément", table: "Notifications"))
        public static let caseDisplayRepresentations: [AcknowledgedItem: DisplayRepresentation] = [
            .pullRequest: DisplayRepresentation(
                title: LocalizedStringResource("notifications.intent.item.pr", defaultValue: "PR", table: "Notifications")),
            .pullRequestUntilTomorrow: DisplayRepresentation(
                title: LocalizedStringResource(
                    "notifications.action.acknowledge-tomorrow", defaultValue: "Reporter à demain", table: "Notifications")),
            .run: DisplayRepresentation(
                title: LocalizedStringResource("notifications.intent.item.run", defaultValue: "Pipeline", table: "Notifications")),
        ]
    }

    public static let title = LocalizedStringResource(
        "notifications.intent.acknowledge", defaultValue: "Acquitter", table: "Notifications")
    public static let isDiscoverable = false
    public static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @Parameter(title: LocalizedStringResource("notifications.intent.id", defaultValue: "Identifiant", table: "Notifications"))
    public var itemID: String

    @Parameter(title: LocalizedStringResource("notifications.intent.item", defaultValue: "Élément", table: "Notifications"))
    public var item: AcknowledgedItem

    @Parameter(title: LocalizedStringResource("notifications.intent.title", defaultValue: "Titre", table: "Notifications"))
    public var title: String

    public init() {}

    public init(itemID: String, item: AcknowledgedItem, title: String) {
        self.itemID = itemID
        self.item = item
        self.title = title
    }

    public func perform() async throws -> some IntentResult {
        switch item {
        case .pullRequest:
            try await NotificationActionContext.perform(.acknowledge, payload: .item(.prAttention, itemID), title: title)
        case .pullRequestUntilTomorrow:
            try await NotificationActionContext.perform(
                .acknowledgeUntilTomorrow, payload: .item(.prAttention, itemID), title: title)
        case .run:
            try await NotificationActionContext.perform(.acknowledge, payload: .item(.runFailed, itemID), title: title)
        }
        return .result()
    }
}

/// "Lu" on a PR comment, "Ne plus suivre" on an issue.
public struct DismissFromNotificationIntent: AppIntent {
    public enum DismissedItem: String, AppEnum {
        case pullRequestComment
        case issue

        public static let typeDisplayRepresentation = TypeDisplayRepresentation(
            name: LocalizedStringResource("notifications.intent.item", defaultValue: "Élément", table: "Notifications"))
        public static let caseDisplayRepresentations: [DismissedItem: DisplayRepresentation] = [
            .pullRequestComment: DisplayRepresentation(
                title: LocalizedStringResource("notifications.action.mark-read", defaultValue: "Lu", table: "Notifications")),
            .issue: DisplayRepresentation(
                title: LocalizedStringResource("notifications.action.unfollow", defaultValue: "Ne plus suivre", table: "Notifications")),
        ]
    }

    public static let title = LocalizedStringResource(
        "notifications.intent.dismiss", defaultValue: "Marquer comme lu", table: "Notifications")
    public static let isDiscoverable = false
    public static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @Parameter(title: LocalizedStringResource("notifications.intent.id", defaultValue: "Identifiant", table: "Notifications"))
    public var itemID: String

    @Parameter(title: LocalizedStringResource("notifications.intent.item", defaultValue: "Élément", table: "Notifications"))
    public var item: DismissedItem

    @Parameter(title: LocalizedStringResource("notifications.intent.title", defaultValue: "Titre", table: "Notifications"))
    public var title: String

    public init() {}

    public init(itemID: String, item: DismissedItem, title: String) {
        self.itemID = itemID
        self.item = item
        self.title = title
    }

    public func perform() async throws -> some IntentResult {
        switch item {
        case .pullRequestComment:
            try await NotificationActionContext.perform(.markRead, payload: .item(.prComment, itemID), title: title)
        case .issue:
            try await NotificationActionContext.perform(.unfollow, payload: .item(.issueUpdated, itemID), title: title)
        }
        return .result()
    }
}

/// "Répondre" on a handoff that waits for an answer.
public struct ReplyToHandoffFromNotificationIntent: AppIntent {
    public static let title = LocalizedStringResource(
        "notifications.intent.reply", defaultValue: "Répondre au handoff", table: "Notifications")
    public static let isDiscoverable = false
    public static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @Parameter(title: LocalizedStringResource("notifications.intent.handoff", defaultValue: "Handoff", table: "Notifications"))
    public var handoffID: String

    @Parameter(title: LocalizedStringResource("notifications.intent.text", defaultValue: "Réponse", table: "Notifications"))
    public var text: String

    @Parameter(title: LocalizedStringResource("notifications.intent.title", defaultValue: "Titre", table: "Notifications"))
    public var title: String

    public init() {}

    public init(handoffID: String, text: String, title: String) {
        self.handoffID = handoffID
        self.text = text
        self.title = title
    }

    public func perform() async throws -> some IntentResult {
        try await NotificationActionContext.perform(.reply, payload: .item(.handoffNeedsYou, handoffID), title: title, text: text)
        return .result()
    }
}

/// "Répondre" on a message of the assistant's in the app's chat.
public struct ReplyToChatFromNotificationIntent: AppIntent {
    public static let title = LocalizedStringResource(
        "notifications.intent.reply_chat", defaultValue: "Répondre à l’assistant", table: "Notifications")
    public static let isDiscoverable = false
    public static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @Parameter(title: LocalizedStringResource("notifications.intent.text", defaultValue: "Réponse", table: "Notifications"))
    public var text: String

    @Parameter(title: LocalizedStringResource("notifications.intent.title", defaultValue: "Titre", table: "Notifications"))
    public var title: String

    public init() {}

    public init(text: String, title: String) {
        self.text = text
        self.title = title
    }

    public func perform() async throws -> some IntentResult {
        let payload = PushPayload(notificationID: "", kind: .chatReply, space: .perso, url: "hub://chat")
        try await NotificationActionContext.perform(.reply, payload: payload, title: title, text: text)
        return .result()
    }
}

extension PushPayload {
    /// The payload an intent rebuilds from its parameters.
    static func item(_ kind: PushKind, _ id: String) -> PushPayload {
        PushPayload(notificationID: "", kind: kind, id: id, space: NotificationCategory(kind: kind)?.space ?? .pro)
    }
}

/// The intent behind a background button, ready to run, or `nil` for a button that opens the
/// app, works on a timer, or does not fit the item.
public enum NotificationIntents {
    public static func intent(
        for action: NotificationAction, payload: PushPayload, title: String, text: String?
    ) -> (any AppIntent)? {
        if action == .reply, payload.kind == .chatReply {
            return ReplyToChatFromNotificationIntent(text: text ?? "", title: title)
        }
        guard let id = payload.id else { return nil }
        switch (action, payload.kind.attentionKind) {
        case (.done, .reminder), (.doneForToday, .reminder):
            return CompleteReminderFromNotificationIntent(reminderID: id, title: title)
        case (.inAnHour, .reminder):
            return SnoozeReminderFromNotificationIntent(reminderID: id, delay: .inAnHour, title: title)
        case (.tomorrow, .reminder):
            return SnoozeReminderFromNotificationIntent(reminderID: id, delay: .tomorrow, title: title)
        case (.acknowledge, .pr):
            return AcknowledgeFromNotificationIntent(itemID: id, item: .pullRequest, title: title)
        case (.acknowledgeUntilTomorrow, .pr):
            return AcknowledgeFromNotificationIntent(itemID: id, item: .pullRequestUntilTomorrow, title: title)
        case (.acknowledge, .build):
            return AcknowledgeFromNotificationIntent(itemID: id, item: .run, title: title)
        case (.markRead, .pr):
            return DismissFromNotificationIntent(itemID: id, item: .pullRequestComment, title: title)
        case (.unfollow, .issue):
            return DismissFromNotificationIntent(itemID: id, item: .issue, title: title)
        case (.reply, .handoff):
            return ReplyToHandoffFromNotificationIntent(handoffID: id, text: text ?? "", title: title)
        default:
            return nil
        }
    }
}
