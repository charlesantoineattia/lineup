import Foundation
import HubCore
import HubIntents

#if os(iOS)
    import UIKit

    /// The callbacks only an application delegate receives: the APNs token and silent pushes.
    /// They extend the shell's delegate (quick actions), since an app has a single one.
    extension LineupAppDelegate {
        @objc func application(
            _ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
        ) -> Bool {
            NotificationCenterRelay.shared.install()
            return true
        }

        @objc func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
            NotificationCenterRelay.shared.didRegister(deviceToken: deviceToken)
        }

        @objc func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
            NotificationCenterRelay.shared.didFailToRegister(error)
        }

        @objc func application(
            _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]
        ) async -> UIBackgroundFetchResult {
            let relayHub = NotificationActionContext.pairedRelayHub()
            guard let refresh = SilentRefresh(userInfo: userInfo, pairedRelayHub: relayHub) else { return .noData }
            await SilentPushInbox.shared.receive(refresh)
            return refresh.changed.isEmpty ? .noData : .newData
        }
    }

#elseif os(macOS)
    import AppKit

    /// The callbacks only an application delegate receives on the Mac: the APNs token and
    /// silent pushes. `LineupApp` adopts it with `@NSApplicationDelegateAdaptor`.
    final class NotificationsAppDelegate: NSObject, NSApplicationDelegate {
        func applicationWillFinishLaunching(_ notification: Notification) {
            NotificationCenterRelay.shared.install()
        }

        func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
            NotificationCenterRelay.shared.didRegister(deviceToken: deviceToken)
        }

        func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
            NotificationCenterRelay.shared.didFailToRegister(error)
        }

        func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
            let relayHub = NotificationActionContext.pairedRelayHub()
            guard let refresh = SilentRefresh(userInfo: userInfo, pairedRelayHub: relayHub) else { return }
            Task { await SilentPushInbox.shared.receive(refresh) }
        }
    }
#endif

/// Silent pushes that arrive before the model is up wait here, then go to `Notifications`.
@MainActor
final class SilentPushInbox {
    static let shared = SilentPushInbox()

    private weak var notifications: Notifications?
    private var pending: [SilentRefresh] = []

    func attach(_ notifications: Notifications) {
        self.notifications = notifications
        let waiting = pending
        pending = []
        Task { for refresh in waiting { await notifications.apply(refresh) } }
    }

    func receive(_ refresh: SilentRefresh) async {
        if let notifications {
            await notifications.apply(refresh)
        } else {
            pending.append(refresh)
        }
    }
}
