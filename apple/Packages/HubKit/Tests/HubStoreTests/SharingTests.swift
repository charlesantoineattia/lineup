import Foundation
import HubAPI
import HubCore
import HubFixtures
import Testing
@testable import HubStore

/// The app and its extensions open the same files from different processes; two stores on one
/// location stand in for them.
@Suite("Files shared between processes")
struct SharingTests {
    let location = StorageLocation.temporary()

    @Test("A write queued by an extension is seen and flushed by the app, and never dropped")
    func outboxAcrossProcesses() async throws {
        let app = Outbox(location: location)
        let notification = Outbox(location: location)
        _ = await app.all
        try await notification.enqueue(Routes.Reminders.done("2026-11-20-appeler-le-comptable").descriptor, label: "Fait")
        try await app.enqueue(Routes.Reminders.snooze("2026-11-20-appeler-le-comptable", until: "2026-11-29 09:00").descriptor, label: "Reporté")
        #expect(await app.all.map(\.label) == ["Fait", "Reporté"])
        #expect(await notification.all.map(\.label) == ["Fait", "Reporté"])

        let result = await app.flush(using: TestClients.mock())
        #expect(result.sent.map(\.label) == ["Fait", "Reporté"])
        #expect(await notification.all.isEmpty)
    }

    @Test("Local state changed by a Live Activity button keeps what the app wrote")
    func localStateAcrossProcesses() async throws {
        let app = LocalState(location: location)
        let activity = LocalState(location: location)
        try await app.saveChecks([1, 2], for: "poulet-riz-brocoli")
        try await activity.saveCooking(.init(step: 4, updated: Fixtures.now), for: "poulet-riz-brocoli")
        #expect(await app.cooking(for: "poulet-riz-brocoli")?.step == 4)
        #expect(await activity.checks(for: "poulet-riz-brocoli") == [1, 2])
        #expect(await LocalState(location: location).value.checks.count == 1)
    }

    @Test("Preferences changed by the app reach the notification extension")
    func preferencesAcrossProcesses() async throws {
        let app = PreferencesStore(location: location)
        let extensionStore = PreferencesStore(location: location)
        #expect(await extensionStore.value.hideWorkTitles)
        try await app.update { $0.hideWorkTitles = false }
        #expect(await extensionStore.value.hideWorkTitles == false)
    }

    @Test("Another process's write reaches the watchers without a read: outbox, local state, preferences", .timeLimit(.minutes(1)))
    func watchersSeeOtherProcesses() async throws {
        let app = HubStores(location: location, keychain: KeychainStore(storage: MemorySecretStorage()))
        let outboxUpdates = Box(await app.outbox.updates())
        let localUpdates = Box(await app.local.updates())
        let preferenceUpdates = Box(await app.preferences.updates())
        #expect(await outboxUpdates.next()?.isEmpty == true)
        #expect(await localUpdates.next() == LocalSnapshot())
        #expect(await preferenceUpdates.next()?.scope == .all)

        try await Outbox(location: location, flushesHere: false)
            .enqueue(Routes.Reminders.done("x").descriptor, label: "Fait")
        try await LocalState(location: location).saveChecks([2], for: "g")
        try await PreferencesStore(location: location).update { $0.scope = .pro }

        #expect(await outboxUpdates.next()?.map(\.label) == ["Fait"])
        #expect(await localUpdates.next()?.checks["g"] == [2])
        #expect(await preferenceUpdates.next()?.scope == .pro)
    }
}

/// An async iterator held across awaits in a test.
final class Box<Element: Sendable>: @unchecked Sendable {
    private var iterator: AsyncStream<Element>.Iterator

    init(_ stream: AsyncStream<Element>) {
        iterator = stream.makeAsyncIterator()
    }

    func next() async -> Element? {
        await iterator.next()
    }
}

enum TestClients {
    static func mock(_ configure: (inout MockOptions) -> Void = { _ in }) -> MockHubClient {
        var options = MockOptions.fixed
        options.latency = .zero
        configure(&options)
        return MockHubClient(options: options)
    }

    static func stores(_ location: StorageLocation = .temporary()) -> HubStores {
        HubStores(location: location, keychain: KeychainStore(storage: MemorySecretStorage()))
    }
}

/// Waits for work a store started in the background (the flush after a request).
func eventually(_ timeout: Duration = .seconds(3), _ condition: @Sendable () async -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while clock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}
