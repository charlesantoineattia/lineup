import Foundation
import HubCore
#if os(iOS)
import UIKit
import UserNotifications
#endif

/// The run's phase changes as time-sensitive local notifications while the app is in the
/// background (DESIGN §7.3, ARCHITECTURE §8). The engine hands over the plan each time the run
/// changes; it is scheduled only in the background and only when the user allowed notifications
/// (A18 asks), and cleared on return, on pause and when the run ends. Nothing on the Mac.
@MainActor
final class PhaseNotifications {
    struct Item: Hashable, Sendable {
        var at: Date
        var title: String
        var body: String
    }

    /// Fewer than the system's 64 pending requests, which the timers share.
    static let limit = 40
    private nonisolated static let prefix = "workout.phase."

    private(set) var inBackground = false
    private var scheduled: [Item] = []
    private var pending: [Item] = []
    private var soundOn = true
    private var applying: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    init() {
        #if os(iOS)
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setBackground(true) }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setBackground(false) }
            },
        ]
        #endif
    }

    /// The phase changes still to come; empty when paused, on a reps step or once the run ended.
    func update(_ items: [Item], soundOn: Bool) {
        pending = Array(items.prefix(Self.limit))
        self.soundOn = soundOn
        apply()
    }

    private func setBackground(_ background: Bool) {
        inBackground = background
        apply(clearingDelivered: !background)
    }

    private func apply(clearingDelivered: Bool = false) {
        let wanted = inBackground ? pending : []
        guard wanted != scheduled || clearingDelivered else { return }
        scheduled = wanted
        let sound = soundOn
        let previous = applying
        applying = Task {
            await previous?.value
            await Self.replace(with: wanted, sound: sound, clearingDelivered: clearingDelivered)
        }
    }

    private nonisolated static func replace(with items: [Item], sound: Bool, clearingDelivered: Bool) async {
        #if os(iOS)
        let center = UNUserNotificationCenter.current()
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        if clearingDelivered {
            let delivered = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(prefix) }
            center.removeDeliveredNotifications(withIdentifiers: delivered)
        }
        let items = items.filter { $0.at.timeIntervalSinceNow > 0.5 }
        guard !items.isEmpty else { return }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }
        for (offset, item) in items.enumerated() {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.interruptionLevel = .timeSensitive
            content.threadIdentifier = "workout"
            content.relevanceScore = 1
            if sound { content.sound = .default }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: item.at.timeIntervalSinceNow, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "\(prefix)\(item.at.timeIntervalSince1970)-\(offset)", content: content, trigger: trigger))
        }
        #endif
    }
}
