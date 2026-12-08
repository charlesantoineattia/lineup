import Foundation
import HubAPI
import HubCore
import HubFixtures
import Testing
@testable import HubStore

@Suite("Who flushes, and in which order")
struct OrderTests {
    let location = StorageLocation.temporary()
    let reminder = "2026-11-20-appeler-le-comptable"

    func posts(_ client: MockHubClient) async -> [String] {
        await client.recordedRequests().filter { $0.method == "POST" }.map(\.path)
    }

    @Test("An extension's successful request sends nothing from the queue; the app sends it")
    func extensionNeverFlushes() async throws {
        let appStores = TestClients.stores(location)
        let extensionStores = HubStores(
            location: location, keychain: KeychainStore(storage: MemorySecretStorage()), flushesOutbox: false)
        #expect(appStores.flushesOutbox && !extensionStores.flushesOutbox)
        try await appStores.outbox.enqueue(Routes.Reminders.done(reminder).descriptor, label: "Fait")

        let extensionClient = TestClients.mock()
        let widget = Repository(client: extensionClient, stores: extensionStores)
        _ = try await widget.fetch(.reminders, Routes.Reminders.list())
        await widget.load(Routes.Reminders.list(), current: .empty) { _ in }
        try await Task.sleep(for: .milliseconds(150))
        #expect(await posts(extensionClient).isEmpty)
        #expect(await extensionStores.outbox.flush(using: extensionClient).isEmpty)
        #expect(await extensionStores.outbox.drain(using: extensionClient).isEmpty)

        let relay = OutboxRelay(outbox: extensionStores.outbox, client: extensionClient, paths: { AsyncStream { $0.yield(true) } })
        await relay.start()
        #expect(await relay.isRunning == false)
        #expect(await posts(extensionClient).isEmpty)
        #expect(await appStores.outbox.pending.count == 1)

        let appClient = TestClients.mock()
        let app = Repository(client: appClient, stores: appStores)
        _ = try await app.fetch(.reminders, Routes.Reminders.list())
        #expect(await eventually { await appStores.outbox.all.isEmpty })
        #expect(await posts(appClient) == ["/reminders/\(reminder)/done"])
    }

    @Test("An extension queues behind a pending write on the same item and sends the others")
    func extensionKeepsOrderPerItem() async throws {
        let stores = HubStores(location: location, keychain: KeychainStore(storage: MemorySecretStorage()), flushesOutbox: false)
        let client = TestClients.mock()
        let notification = Repository(client: client, stores: stores)
        try await stores.outbox.enqueue(Routes.Reminders.done(reminder).descriptor, label: "Fait")

        let behind = try await notification.send(Routes.Reminders.snooze(reminder, until: "2026-11-29 09:00"), label: "Reporté")
        guard case .queued = behind else {
            Issue.record("a write on an item with a pending write must wait behind it")
            return
        }
        #expect(await posts(client).isEmpty)
        #expect(await stores.outbox.pending.map(\.label) == ["Fait", "Reporté"])

        _ = try? await notification.send(Routes.Handoffs.done("autre"), label: "Autre")
        #expect(await posts(client) == ["/handoffs/autre/done"], "another item goes at once")

        try await stores.outbox.enqueue(Routes.Dev.ack(pr: "12").descriptor, label: "PR 12 vue")
        _ = try? await notification.send(Routes.Dev.markRead(pr: "13"), label: "PR 13 lue")
        #expect(await posts(client).last == "/dev/prs/13/read", "another PR goes at once")
        let samePR = try await notification.send(Routes.Dev.markRead(pr: "12"), label: "PR 12 lue")
        guard case .queued = samePR else {
            Issue.record("a write on the same PR must wait behind it")
            return
        }
    }

    @Test("The item of a path: its kind and id, two segments under /dev")
    func itemOfAPath() {
        #expect(Outbox.sameItem("/reminders/a/done", "/reminders/a/restore"))
        #expect(!Outbox.sameItem("/reminders/a/done", "/reminders/b/done"))
        #expect(!Outbox.sameItem("/reminders", "/reminders/a/done"))
        #expect(Outbox.sameItem("/dev/prs/12/ack", "/dev/prs/12/read"))
        #expect(!Outbox.sameItem("/dev/prs/12/ack", "/dev/prs/13/read"))
        #expect(!Outbox.sameItem("/dev/prs/12/ack", "/dev/builds/12/ack"))
        #expect(Outbox.sameItem("/dev/prs/ack-all", "/dev/prs/12/ack"), "a bulk route touches every PR")
        #expect(Outbox.sameItem("/dev/issues", "/dev/issues/7/read"))
        #expect(!Outbox.sameItem("/dev/issues", "/dev/prs/7/read"))
        #expect(Outbox.sameItem("/dev/news/read", "/dev/prs/12/read"), "reading the news touches every PR")
        #expect(Outbox.sameItem("/dev/issues/7/read", "/dev/news/read"))
        #expect(Outbox.sameItem("/dev/news/read", "/dev/builds/b1/ack"))
        #expect(!Outbox.sameItem("/dev/news/read", "/reminders/a/done"))
    }

    @Test("In the app, a new write goes after the queued ones")
    func appSendsQueueFirst() async throws {
        let client = TestClients.mock()
        let stores = TestClients.stores(location)
        let repository = Repository(client: client, stores: stores)
        await client.setOffline(true)
        let first = try await repository.send(Routes.Reminders.done(reminder), label: "Fait")
        guard case .queued = first else {
            Issue.record("expected the offline write to be queued")
            return
        }
        await client.setOffline(false)
        _ = try? await repository.send(Routes.Reminders.snooze(reminder, until: "2026-11-29 09:00"), label: "Reporté")
        #expect(await posts(client).suffix(2) == ["/reminders/\(reminder)/done", "/reminders/\(reminder)/snooze"])
        #expect(await stores.outbox.all.isEmpty)
    }

    @Test("In the app, a write on an item whose queued write cannot go is queued behind it")
    func appQueuesBehindAStuckQueue() async throws {
        let client = TestClients.mock()
        await client.fail("POST /reminders/*/done", with: .server(status: 502, code: nil, detail: nil))
        let stores = TestClients.stores(location)
        let repository = Repository(client: client, stores: stores)
        try await stores.outbox.enqueue(Routes.Reminders.done(reminder).descriptor, label: "Fait")

        let result = try await repository.send(Routes.Reminders.snooze(reminder, until: "2026-11-29 09:00"), label: "Reporté")
        guard case .queued = result else {
            Issue.record("expected the write to wait behind the queue")
            return
        }
        #expect(await posts(client) == ["/reminders/\(reminder)/done"])
        #expect(await stores.outbox.pending.map(\.label) == ["Fait", "Reporté"])
    }

    @Test(
        "In the app, a queued write the hub keeps refusing for now holds back no other item",
        arguments: [APIError.disabled(detail: "off"), .upstream(detail: "GitHub"), .rateLimited(retryAfter: nil)])
    func stuckHeadHoldsBackNoOtherItem(_ answer: APIError) async throws {
        let client = TestClients.mock()
        await client.fail("POST /reminders/*/done", with: answer)
        let stores = TestClients.stores(location)
        let repository = Repository(client: client, stores: stores)
        try await stores.outbox.enqueue(Routes.Reminders.done(reminder).descriptor, label: "Fait")

        let others = ["2026-11-01-vitamines", "2026-11-03-arroser-les-plantes", "2026-11-24-sortir-les-poubelles"]
        for id in others {
            let result = try await repository.send(Routes.Reminders.snooze(id, until: "2026-11-29 09:00"), label: id)
            guard case .sent = result else {
                Issue.record("a write on another item must go at once, got \(result)")
                return
            }
        }
        #expect(await posts(client).filter { $0.hasSuffix("/snooze") }.count == 3)
        #expect(await eventually { await stores.outbox.pending.first?.attempts ?? 0 >= 1 })
        #expect(await stores.outbox.pending.map(\.label) == ["Fait"])
    }

    @Test("A revoked pairing during the queue is thrown, not queued")
    func appStopsOnRevokedPairing() async throws {
        let client = TestClients.mock()
        await client.fail("POST /reminders/*/done", with: .unauthorized)
        let stores = TestClients.stores(location)
        let repository = Repository(client: client, stores: stores)
        try await stores.outbox.enqueue(Routes.Reminders.done(reminder).descriptor, label: "Fait")
        await #expect(throws: APIError.unauthorized) {
            _ = try await repository.send(Routes.Reminders.snooze(reminder, until: "2026-11-29 09:00"), label: "Reporté")
        }
        #expect(await stores.outbox.pending.map(\.label) == ["Fait"])
    }

    @Test("A sent entry the outbox file cannot drop is sent once, and the drain returns")
    func readOnlyStateFolder() async throws {
        let client = TestClients.mock()
        let outbox = Outbox(location: location)
        try await outbox.enqueue(Routes.Reminders.done(reminder).descriptor, label: "Fait")
        let folder = location.state.path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }

        let drained = await outbox.drain(using: client)
        guard case .transport? = drained.stoppedBy else {
            Issue.record("expected the drain to stop on the outbox file, got \(String(describing: drained.stoppedBy))")
            return
        }
        #expect(drained.sent.isEmpty)
        #expect(await posts(client) == ["/reminders/\(reminder)/done"])
        let flushed = await outbox.flush(using: client)
        #expect(flushed.sent.isEmpty, "a flush never says sent for an entry it kept")
        #expect(await outbox.pending.count == 1)
    }

    @Test("Drain waits for the flush in progress, then sends what was queued meanwhile")
    func drainAfterRunningFlush() async throws {
        let client = TestClients.mock { $0.latency = .milliseconds(80) }
        let outbox = Outbox(location: location)
        try await outbox.enqueue(Routes.Reminders.done(reminder).descriptor, label: "Un")
        async let first = outbox.flush(using: client)
        try await Task.sleep(for: .milliseconds(20))
        try await Outbox(location: location).enqueue(Routes.Handoffs.done("autre").descriptor, label: "Deux")
        let drained = await outbox.drain(using: client)
        #expect(await first.sent.count >= 1)
        #expect(drained.stoppedBy == nil)
        #expect(await outbox.pending.isEmpty)
        #expect(await posts(client) == ["/reminders/\(reminder)/done", "/handoffs/autre/done"])
    }

    @Test("Never paired stops a flush without saying the pairing was revoked")
    func notPairedIsNotRevoked() async throws {
        let outbox = Outbox(location: location)
        try await outbox.enqueue(Routes.Reminders.done(reminder).descriptor, label: "Fait")
        let result = await outbox.flush(using: NeverPairedClient())
        #expect(result.stoppedBy == .notPaired)
        #expect(result.revokedPairing == false)
    }

    @Test("A refused write is failed, not pending; a queued create is found by its entry id")
    func pendingMarks() async throws {
        let client = TestClients.mock()
        let outbox = Outbox(location: location)
        let refused = try await outbox.enqueue(Routes.Reminders.done("nope").descriptor, label: "Fait : nope")
        let create = Routes.Reminders.create(ReminderForm(title: "Un", on: "2026-11-28 09:00"), idempotencyKey: "k-1")
        let created = try await outbox.enqueue(create.descriptor, label: "Rappel « Un »")
        #expect(await outbox.isPending(refused.path))
        #expect(await outbox.entry(id: created.id)?.isFailed == false)

        await client.fail("POST /reminders", with: .server(status: 502, code: nil, detail: nil))
        _ = await outbox.flush(using: client)
        #expect(await outbox.isPending(refused.path) == false)
        #expect(await outbox.isFailed(refused.path))
        #expect(await outbox.entry(id: refused.id)?.failure?.status == 404)
        #expect(await outbox.entry(id: created.id)?.isFailed == false)
        #expect(await outbox.isFailed("/reminders") == false)
    }

    @Test("The relay flushes again when a flush stopped offline, even with no offline path seen")
    func relayAfterStalledFlush() async throws {
        let client = TestClients.mock()
        let outbox = Outbox(location: location)
        let (paths, network) = AsyncStream.makeStream(of: Bool.self)
        let relay = OutboxRelay(outbox: outbox, client: client, paths: { paths })
        let flushes = await outbox.flushes()
        var results = flushes.makeAsyncIterator()

        try await outbox.enqueue(Routes.Reminders.done(reminder).descriptor, label: "Au lancement")
        await client.setOffline(true)
        await relay.start()
        #expect(await results.next()?.stoppedBy == .offline)
        #expect(await outbox.isStalledOnNetwork)

        await client.setOffline(false)
        network.yield(true)
        #expect(await results.next()?.sent.map(\.label) == ["Au lancement"])
        #expect(await outbox.isStalledOnNetwork == false)
        await relay.stop()
    }

    @Test("A store's stamp is the one its own write left, not a later write's")
    func stampOfOwnWrite() throws {
        let file = SharedFile(url: location.outbox, in: location)
        let written = try file.update { _ in Data("[]".utf8) }
        #expect(written == file.stamp)
        let unchanged = try file.update { $0 }
        #expect(unchanged == written)
    }

}

/// The app's client before pairing: every call answers "not paired".
struct NeverPairedClient: HubClientProtocol {
    func send<Response: Sendable>(_ endpoint: Endpoint<Response>) async throws(APIError) -> Response {
        throw .notPaired
    }

    func fetch<Response: Sendable>(_ endpoint: Endpoint<Response>, ifNoneMatch etag: String?) async throws(APIError) -> Fetched<Response> {
        throw .notPaired
    }

    func perform(_ request: RequestDescriptor) async throws(APIError) -> RawResponse {
        throw .notPaired
    }
}
