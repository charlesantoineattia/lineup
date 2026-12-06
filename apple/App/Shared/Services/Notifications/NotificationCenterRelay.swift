import Foundation
import HubCore
import HubIntents
import UserNotifications

/// What the app needs from a notification response, read once on the system's thread.
struct NotificationResponse: Sendable {
    var requestID: String
    var isDefaultTap: Bool
    var action: NotificationAction?
    var category: NotificationCategory?
    var payload: PushPayload?
    var title: String
    var threadID: String
    var text: String?
    var timerKey: String?

    init(_ response: UNNotificationResponse) {
        let content = response.notification.request.content
        requestID = response.notification.request.identifier
        isDefaultTap = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        action = NotificationAction(rawValue: response.actionIdentifier)
        category = NotificationCategory(rawValue: content.categoryIdentifier)
        payload = NotificationActionContext.source(of: content.userInfo).payload
        title = content.title
        threadID = content.threadIdentifier
        text = (response as? UNTextInputNotificationResponse)?.userText
        timerKey = category == .timerDone ? content.userInfo[Self.timerKeyInfo] as? String : nil
    }

    /// `TimerAlarms.keyInfo`, which is main-actor isolated while a response is read off it.
    static let timerKeyInfo = "timer"
}

/// The notification center's delegate. It is installed before launch finishes, as the system
/// asks, so a tap that launched the app is not lost; responses wait here until
/// `Notifications.start(model:)` attaches, and the APNs token stays for every model that does.
@MainActor
final class NotificationCenterRelay: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationCenterRelay()

    private weak var notifications: Notifications?
    private var pendingResponses: [(response: NotificationResponse, handled: CheckedContinuation<Void, Never>)] = []
    private var deviceToken: Data?
    private var pendingSettings = false

    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// A new model's notifications take over: the token goes to them, then the responses that
    /// waited, whose system callbacks complete once each one is handled.
    func attach(_ notifications: Notifications) {
        self.notifications = notifications
        let waiting = pendingResponses
        let settings = pendingSettings
        pendingResponses = []
        pendingSettings = false
        Task {
            if let deviceToken { await notifications.didRegister(deviceToken: deviceToken) }
            for (response, handled) in waiting {
                await notifications.handle(response)
                handled.resume()
            }
            if settings { notifications.openSettings() }
        }
    }

    func didRegister(deviceToken: Data) {
        self.deviceToken = deviceToken
        guard let notifications else { return }
        Task { await notifications.didRegister(deviceToken: deviceToken) }
    }

    func didFailToRegister(_ error: any Error) {
        notifications?.didFailToRegister(error)
    }

    /// Returns once the response is handled, so the system keeps the app running until the
    /// write is sent, even when the model is not up yet.
    private func deliver(_ response: NotificationResponse) async {
        if let notifications {
            await notifications.handle(response)
        } else {
            await withCheckedContinuation { pendingResponses.append((response, $0)) }
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    // The completion handlers are called on the main actor: UIKit asserts when a response's
    // handler comes back on another thread, which the async forms of these methods do.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let response = NotificationResponse(response)
        nonisolated(unsafe) let done = completionHandler
        Task { @MainActor in
            await self.deliver(response)
            done()
        }
    }

    /// In the foreground the banner shows, since the app may be on another screen, except for
    /// what the app already says: a kitchen timer or a workout step it rings for itself, and a
    /// push about the item on screen. Those go to the Notification Center quietly. A relayed
    /// push from a hub this device is not paired with does not show at all.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let content = notification.request.content
        let category = NotificationCategory(rawValue: content.categoryIdentifier)
        let source = NotificationActionContext.source(of: content.userInfo)
        let payload = source.payload
        nonisolated(unsafe) let done = completionHandler
        if source.isForeign {
            done([])
            return
        }
        Task { @MainActor in
            let quiet = category == .timerDone || category == .workoutStep || self.notifications?.isShowing(payload) == true
            done(quiet ? [.list] : [.banner, .list, .sound, .badge])
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, openSettingsFor notification: UNNotification?) {
        Task { @MainActor in
            if let notifications = self.notifications {
                notifications.openSettings()
            } else {
                self.pendingSettings = true
            }
        }
    }
}
