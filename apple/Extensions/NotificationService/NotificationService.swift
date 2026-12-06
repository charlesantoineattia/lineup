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
/// - a push a hub sent through the relay (hub-api.md §11.4) shows only when its
///   `relay_hub` is the paired hub's; its `ref` is fetched the same way. Another hub's push
///   shows a fixed line, with no sound, badge or buttons;
/// - a due reminder that repeats gets the "Fait pour aujourd'hui" buttons;
/// - every push carries its space for the Focus filter.
final class NotificationService: UNNotificationServiceExtension, @unchecked Sendable {
    private let lock = NSLock()
    private var pending: (content: UNMutableNotificationContent, source: PushSource, deliver: (UNNotificationContent) -> Void)?
    private var work: Task<Void, Never>?

    override func didReceive(
        _ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        let source = NotificationActionContext.source(of: request.content.userInfo)
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent, source != .other else {
            contentHandler(request.content)
            return
        }
        if let space = source.payload?.space { content.filterCriteria = space.rawValue }
        lock.withLock {
            pending = (content, source, contentHandler)
            work = Task { [weak self] in
                let rewrite = await Rewrite.make(for: source)
                self?.finish(with: rewrite)
            }
        }
    }

    /// The system's deadline: the push shows as it came, with its space; another hub's push
    /// still shows only the fixed line.
    override func serviceExtensionTimeWillExpire() {
        lock.withLock { work }?.cancel()
        let source = lock.withLock { pending?.source }
        finish(with: source?.isForeign == true ? Rewrite(foreign: true) : nil)
    }

    private func finish(with rewrite: Rewrite?) {
        guard let (content, _, deliver) = lock.withLock({ () -> (UNMutableNotificationContent, PushSource, (UNNotificationContent) -> Void)? in
            defer { pending = nil }
            return pending
        }) else { return }
        rewrite?.apply(to: content)
        deliver(content)
    }
}

/// The changes worked out for one push, as plain values.
struct Rewrite: Sendable {
    /// The paired hub's text and the item it names. The item always goes into the payload, so a
    /// tap and the buttons need no second fetch; the words show only when `showsText`.
    var push: PushRewrite?
    var foreign = false
    var category: NotificationCategory?

    static func make(for source: PushSource) async -> Rewrite? {
        guard let repository = NotificationActionContext.pairedRepository() else {
            return source.isForeign ? Rewrite(foreign: true) : nil
        }
        let source = await source.confirmed { await NotificationActionContext.refreshRelayHub(using: repository) }
        if source.isForeign { return Rewrite(foreign: true) }
        var rewrite = Rewrite()
        let push = await PushRewrite.make(for: source, client: repository.client) {
            await repository.stores.preferences.value.hideWorkTitles
        }
        rewrite.push = push
        if let payload = push.payload, payload.kind == .reminderDue, let id = payload.id,
            let reminders = await repository.cached(.reminders, as: RemindersResponse.self),
            reminders.value.reminders.first(where: { $0.id == id })?.repeats == true
        {
            rewrite.category = .reminderDueRepeating
        }
        return rewrite
    }

    func apply(to content: UNMutableNotificationContent) {
        if foreign {
            content.title = NotificationCopy.foreignTitle
            content.subtitle = ""
            content.body = NotificationCopy.foreignBody
            content.categoryIdentifier = ""
            content.threadIdentifier = "relay.foreign"
            content.sound = nil
            content.badge = nil
            content.interruptionLevel = .passive
            content.relevanceScore = 0
            return
        }
        if let category { content.categoryIdentifier = category.rawValue }
        guard let push, let payload = push.payload else { return }
        let hub = content.userInfo["hub"] as? [String: Any] ?? [:]
        content.userInfo["hub"] = hub.merging(payload.userInfoObject) { $1 }
        content.filterCriteria = payload.space.rawValue
        guard let text = push.text else { return }
        if let category = NotificationCategory(kind: text.kind), content.categoryIdentifier.isEmpty {
            content.categoryIdentifier = category.rawValue
        }
        guard push.showsText, !text.title.isEmpty else { return }
        content.title = text.title
        content.subtitle = text.subtitle
        content.body = text.body
    }
}
