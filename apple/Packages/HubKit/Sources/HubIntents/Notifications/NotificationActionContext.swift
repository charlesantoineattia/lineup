import Foundation
import HubAPI
import HubCore
import HubStore
import Synchronization

/// Where a notification button gets its API from. The app hands over its own repository at
/// launch (the mock one with `-HubMock 1`); a button pressed while the app is not running, or
/// the Notification Service Extension, opens the paired one from the Keychain and the App Group.
public enum NotificationActionContext {
    private static let appRepository = Mutex<Repository?>(nil)

    public static func use(_ repository: Repository?) {
        appRepository.withLock { $0 = repository }
    }

    public static func repository() -> Repository? {
        appRepository.withLock { $0 } ?? pairedRepository()
    }

    /// The repository of the paired device, or `nil` when it is not paired.
    public static func pairedRepository() -> Repository? {
        let keychain = KeychainStore.shared()
        guard let pairing = try? keychain.pairing(),
            let configuration = HubClient.Configuration(host: pairing.host, appVersion: appVersion),
            let location = StorageLocation.shared()
        else { return nil }
        let client = HubClient(configuration: configuration, token: { keychain.token() })
        return Repository(client: client, stores: HubStores(location: location, keychain: keychain))
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// Plans and runs a button. Answers whether the write was queued for later.
    @discardableResult
    public static func perform(
        _ action: NotificationAction, payload: PushPayload, title: String = "", text: String? = nil,
        now: Date = .now
    ) async throws(APIError) -> Bool {
        guard let repository = repository() else { throw .notPaired }
        var reminder: Reminder?
        if payload.kind == .reminderDue, let id = payload.id {
            reminder = await repository.cached(.reminders, as: RemindersResponse.self)?.value.reminders.first { $0.id == id }
        }
        let plan = NotificationActionPlanner(now: now).plan(action, payload: payload, title: title, text: text, reminder: reminder)
        guard case .write(let write) = plan else { return false }
        return try await write.run(on: repository)
    }
}
