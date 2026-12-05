import Foundation
import HubAPI
import HubCore
import HubFixtures
import Testing
@testable import HubStore

@Suite("Outbox flushes and watching")
struct SyncTests {
    let location = StorageLocation.temporary()

    func done(_ id: String = "2026-11-20-appeler-le-comptable") -> RequestDescriptor {
        Routes.Reminders.done(id).descriptor
    }

    @Test("A successful request flushes what waited in the outbox")
    func flushAfterSuccess() async throws {
        let client = TestClients.mock()
        let stores = TestClients.stores(location)
        let repository = Repository(client: client, stores: stores)
        try await stores.outbox.enqueue(done(), label: "Fait")
        _ = try await repository.fetch(.reminders, Routes.Reminders.list())
        #expect(await eventually { await stores.outbox.all.isEmpty })
        let posts = await client.recordedRequests().filter { $0.method == "POST" }
        #expect(posts.map(\.path).contains { $0.hasSuffix("/done") })
    }

    @Test("The relay flushes at launch and when the network comes back, not on every path update")
    func relay() async throws {
        let client = TestClients.mock()
        let outbox = Outbox(location: location)
        let (paths, network) = AsyncStream.makeStream(of: Bool.self)
        let relay = OutboxRelay(outbox: outbox, client: client, paths: { paths })
        let flushes = await outbox.flushes()
        var results = flushes.makeAsyncIterator()

        try await outbox.enqueue(done(), label: "Au lancement")
        await relay.start()
        #expect(await results.next()?.sent.map(\.label) == ["Au lancement"])

        await client.setOffline(true)
        try await outbox.enqueue(done(), label: "Hors ligne")
        network.yield(false)
        await client.setOffline(false)
        network.yield(true)
        #expect(await results.next()?.sent.map(\.label) == ["Hors ligne"])
        network.yield(true)
        #expect(await relay.isRunning)
        await relay.stop()
        #expect(await relay.isRunning == false)
        #expect(await outbox.all.isEmpty)
    }

    @Test("A 401 during a flush says the pairing is revoked and keeps the queue")
    func revoked() async throws {
        let client = TestClients.mock()
        await client.fail("POST /reminders/*/done", with: .unauthorized)
        let outbox = Outbox(location: location)
        try await outbox.enqueue(done(), label: "Fait")
        let result = await outbox.flush(using: client)
        #expect(result.revokedPairing)
        #expect(await outbox.pending.count == 1)
    }

    @Test("The queue is watched: every change and the pending mark of a row")
    func watching() async throws {
        let outbox = Outbox(location: location)
        let updates = await outbox.updates()
        var iterator = updates.makeAsyncIterator()
        #expect(await iterator.next()?.isEmpty == true)

        let entry = try await outbox.enqueue(done(), label: "Fait")
        #expect(await iterator.next()?.map(\.label) == ["Fait"])
        #expect(await outbox.isPending(entry.path))
        #expect(await !outbox.isPending("/reminders/other/done"))

        try await outbox.abandon(entry.id)
        #expect(await iterator.next()?.isEmpty == true)
        #expect(await outbox.flushIfPending(using: TestClients.mock()).isEmpty)
    }

    @Test("A flush asked while one runs waits for it and gets its result, sending nothing twice")
    func singleFlush() async throws {
        let client = TestClients.mock { $0.latency = .milliseconds(80) }
        let outbox = Outbox(location: location)
        try await outbox.enqueue(done(), label: "Fait")
        async let first = outbox.flush(using: client)
        try await Task.sleep(for: .milliseconds(20))
        let second = await outbox.flush(using: client)
        #expect(second.sent.map(\.label) == ["Fait"])
        #expect(await first.sent.count == 1)
        #expect(await client.recordedRequests().filter { $0.method == "POST" }.count == 1)
    }

    @Test("Pull to refresh while a flush runs reports what that flush sent")
    func flushNowWhileBusy() async throws {
        let client = TestClients.mock { $0.latency = .milliseconds(80) }
        let outbox = Outbox(location: location)
        try await outbox.enqueue(done(), label: "Fait")
        let relay = OutboxRelay(outbox: outbox, client: client, paths: { AsyncStream { _ in } })
        async let first = outbox.flush(using: client)
        try await Task.sleep(for: .milliseconds(20))
        let refreshed = await relay.flushNow()
        #expect(refreshed.sent.map(\.label) == ["Fait"])
        #expect(await first.sent.count == 1)
    }
}

@Suite("Repository extras")
struct RepositoryExtrasTests {
    let location = StorageLocation.temporary()

    @Test("A 304 with the cache wiped in between fetches again and caches the answer")
    func notModifiedWithoutCache() async throws {
        let client = TestClients.mock()
        let stores = TestClients.stores(location)
        let repository = Repository(client: client, stores: stores)
        let first = try await repository.fetch(.guides, Routes.Guides.list())
        #expect(first.etag != nil)
        let etag = try #require(await stores.cache.etag(.guides))
        await stores.cache.remove(.guides)
        try await stores.cache.write(.guides, body: Data(#"{"guides": "not a list"}"#.utf8), etag: etag)

        let again = try await repository.fetch(.guides, Routes.Guides.list())
        #expect(again.value == first.value)
        #expect(await stores.cache.read(.guides, as: GuidesResponse.self)?.value == first.value)
    }

    @Test("Freshness: the checked time, and stale after 60 seconds")
    func staleness() async throws {
        let client = TestClients.mock()
        let stores = TestClients.stores(location)
        let clock = TestNow(Fixtures.now)
        let repository = Repository(client: client, stores: stores, now: { clock.value })
        #expect(await repository.isStale(.dev))
        _ = try await repository.fetch(.dev, Routes.Dev.activity())
        #expect(await repository.checkedAt(.dev) == Fixtures.now)
        clock.value = Fixtures.now.addingTimeInterval(30)
        #expect(await repository.isStale(.dev) == false)
        clock.value = Fixtures.now.addingTimeInterval(61)
        #expect(await repository.isStale(.dev))
    }

    @Test("Prefetch fetches only what is missing, within its limit")
    func prefetch() async throws {
        let client = TestClients.mock()
        let stores = TestClients.stores(location)
        let repository = Repository(client: client, stores: stores)
        _ = try await repository.fetch(.guide(id: "programme-haut-du-corps"), Routes.Guides.get("programme-haut-du-corps"))
        let ids = ["programme-haut-du-corps", "poulet-riz-brocoli", "detartrer-la-machine-a-cafe", "poulet-riz-brocoli"]
        let items = ids.map { (key: CacheKey.guide(id: $0), endpoint: Routes.Guides.get($0)) }
        await repository.prefetch(items, limit: 1)
        let gets = await client.recordedRequests().filter { $0.method == "GET" && $0.path.contains("/guides/") }
        #expect(gets.count == 2, "the cached one is skipped, then one fetch for the limit")
        #expect(await stores.cache.contains(.guide(id: "poulet-riz-brocoli")))
        #expect(await stores.cache.contains(.guide(id: "detartrer-la-machine-a-cafe")) == false)

        await repository.prefetch(items)
        #expect(await stores.cache.contains(.guide(id: "detartrer-la-machine-a-cafe")))
    }

    @Test("Guide images are prefetched once for offline reading")
    func imagePrefetch() async throws {
        let client = TestClients.mock()
        let stores = TestClients.stores(location)
        let images = stores.images(client: client)
        let name = "images/847a90a36fa88b38bb3a8fcb607a1854252f02c1329d0a1cbc9913eadb226261.png"
        #expect(await images.prefetch([name, name, "images/not-a-hash.png"], kind: .guide) == 1)
        #expect(await images.cached(name) != nil)
    }

    @Test("Maintenance applies retention and drops old runs; clearing the cache keeps pending writes")
    func maintenance() async throws {
        let stores = TestClients.stores(location)
        try await stores.cache.write(.meals(day: LocalDay(year: 2026, month: 9, day: 1)), body: Data("{}".utf8), etag: nil)
        try await stores.cache.write(.dev, body: try Fixtures.data("dev"), etag: "1")
        try await stores.local.saveRun(RunState(session: 0, index: 0, done: [], startedAt: Fixtures.now), for: "g")
        try await stores.outbox.enqueue(Routes.Reminders.done("x").descriptor, label: "x")

        let removed = await stores.maintain(now: Fixtures.now.addingTimeInterval(7 * 3600))
        #expect(removed == ["meals-2026-09-01"])
        #expect(await stores.local.value.runs.isEmpty)
        #expect(await stores.cache.size() > 1000)

        await stores.clearCache()
        #expect(await stores.cache.size() == 0)
        #expect(await stores.outbox.all.count == 1)
    }
}

final class TestNow: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Date

    init(_ date: Date) { stored = date }

    var value: Date {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
