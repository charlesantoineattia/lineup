import Foundation
import HubAPI
import HubCore
import HubIntents
import HubStore
import UserNotifications

/// Rewrites a push before it shows (ARCHITECTURE §8, DESIGN §11.1):
/// - an Azure DevOps push travels with a generic text and no item; `GET /notifications/{n}` gives the
///   item, and the real title and body unless this device hides Azure DevOps titles. On any failure
///   the generic text stays and the app resolves the item when it is tapped;
/// - a due reminder that repeats gets the "Fait pour aujourd'hui" buttons;
/// - every push carries its space for the Focus filter.
final class NotificationService: UNNotificationServiceExtension, @unchecked Sendable {
    private let lock = NSLock()
    private var pending: (content: UNMutableNotificationContent, deliver: (UNNotificationContent) -> Void)?
    private var work: Task<Void, Never>?

    override func didReceive(
        _ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent,
            let payload = PushPayload(userInfo: request.content.userInfo)
        else {
            contentHandler(request.content)
            return
        }
        content.filterCriteria = payload.space.rawValue
        lock.withLock {
            pending = (content, contentHandler)
            work = Task { [weak self] in
                let rewrite = await Rewrite.make(for: payload)
                self?.finish(with: rewrite)
            }
        }
    }

    /// The system's deadline: the push shows as it came, with its space.
    override func serviceExtensionTimeWillExpire() {
        lock.withLock { work }?.cancel()
        finish(with: nil)
    }

    private func finish(with rewrite: Rewrite?) {
        guard let (content, deliver) = lock.withLock({ () -> (UNMutableNotificationContent, (UNNotificationContent) -> Void)? in
            defer { pending = nil }
            return pending
        }) else { return }
        rewrite?.apply(to: content)
        deliver(content)
    }
}

/// The changes worked out for one push, as plain values.
struct Rewrite: Sendable {
    /// The server's text of an Azure DevOps push. Its item always goes into the payload, so a tap and
    /// the buttons need no second fetch; its words show only when titles are not hidden.
    var text: NotificationText?
    var showsText = true
    var category: NotificationCategory?

    static func make(for payload: PushPayload) async -> Rewrite? {
        guard let repository = NotificationActionContext.pairedRepository() else { return nil }
        var rewrite = Rewrite()
        if payload.isWork {
            rewrite.text = try? await repository.client.send(Routes.notification(payload.notificationID))
            rewrite.showsText = await !repository.stores.preferences.value.hideWorkTitles
        }
        if (rewrite.text?.kind ?? payload.kind) == .reminderDue, let id = rewrite.text?.id ?? payload.id,
            let reminders = await repository.cached(.reminders, as: RemindersResponse.self),
            reminders.value.reminders.first(where: { $0.id == id })?.repeats == true
        {
            rewrite.category = .reminderDueRepeating
        }
        return rewrite
    }

    func apply(to content: UNMutableNotificationContent) {
        if let category { content.categoryIdentifier = category.rawValue }
        guard let text else { return }
        if var hub = content.userInfo["hub"] as? [String: Any] {
            let known = PushPayload(notificationID: "", kind: text.kind, id: text.id, space: text.space)
            hub["id"] = text.id
            hub["kind"] = text.kind.rawValue
            hub["space"] = text.space.rawValue
            if let url = known.openURL { hub["url"] = url.absoluteString }
            content.userInfo["hub"] = hub
        }
        if let category = NotificationCategory(kind: text.kind), content.categoryIdentifier.isEmpty {
            content.categoryIdentifier = category.rawValue
        }
        guard showsText, !text.title.isEmpty else { return }
        content.title = text.title
        content.subtitle = text.subtitle
        content.body = text.body
    }
}
