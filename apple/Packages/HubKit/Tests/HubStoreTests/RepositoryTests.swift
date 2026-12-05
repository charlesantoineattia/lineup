import Foundation
import HubAPI
import HubCore
import HubFixtures
import Testing
@testable import HubStore

@Suite("Repository")
struct RepositoryTests {
    final class Published: @unchecked Sendable {
        var states: [Loadable<RemindersResponse>] = []
    }

    func repository() -> (Repository, MockHubClient) {
        var options = MockOptions.fixed
        options.latency = .zero
        let client = MockHubClient(options: options)
        let stores = HubStores(location: .temporary(), keychain: KeychainStore(storage: MemorySecretStorage()))
        return (Repository(client: client, stores: stores), client)
    }

    @Test("A first load publishes the server's answer; the next one starts from the cache")
    func cachedThenFresh() async throws {
        let (repository, _) = repository()
        let published = Published()
        await repository.load(.reminders, Routes.Reminders.list(), current: .empty) { published.states.append($0) }
        #expect(published.states.count == 1)
        #expect(published.states.first?.isFresh == true)

        published.states = []
        await repository.load(.reminders, Routes.Reminders.list(), current: .empty) { published.states.append($0) }
        #expect(published.states.count == 2)
        if case .cached = published.states.first {} else { Issue.record("expected the cached snapshot first") }
        #expect(published.states.last?.isFresh == true)
    }

    @Test("Offline, a load keeps the cached value and a write goes to the outbox")
    func offline() async throws {
        let (repository, client) = repository()
        let published = Published()
        await repository.load(.reminders, Routes.Reminders.list(), current: .empty) { published.states.append($0) }
        let reminder = try #require(published.states.last?.value?.reminders.first)

        await client.setOffline(true)
        published.states = []
        await repository.load(.reminders, Routes.Reminders.list(), current: .empty) { published.states.append($0) }
        #expect(published.states.last?.error == .offline)
        #expect(published.states.last?.value != nil)

        let result = try await repository.send(Routes.Reminders.done(reminder.id), label: "Fait")
        guard case .queued(let entry) = result else {
            Issue.record("expected the write to be queued")
            return
        }
        #expect(entry.label == "Fait")
        #expect(await repository.stores.outbox.pending.count == 1)
    }

    @Test("A new write waits behind the queued ones, and goes straight out once they are sent")
    func ordered() async throws {
        let (repository, client) = repository()
        let published = Published()
        await repository.load(.reminders, Routes.Reminders.list(), current: .empty) { published.states.append($0) }
        let reminder = try #require(published.states.last?.value?.reminders.first)
        let outbox = repository.stores.outbox

        await client.setOffline(true)
        _ = try await repository.send(Routes.Reminders.done(reminder.id), label: "Fait")
        let second = try await repository.send(Routes.Reminders.done(reminder.id), label: "Encore")
        guard case .queued = second else {
            Issue.record("expected the second write to be queued behind the first")
            return
        }
        #expect(await outbox.pending.map(\.label) == ["Fait", "Encore"])

        await client.setOffline(false)
        let third = try await repository.send(Routes.Reminders.done(reminder.id), label: "Enfin")
        guard case .sent = third else {
            Issue.record("expected the queue to flush, then the write to be sent")
            return
        }
        #expect(await outbox.pending.isEmpty)
    }
}
