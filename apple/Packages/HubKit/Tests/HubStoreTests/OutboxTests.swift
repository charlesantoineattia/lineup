import Foundation
import HubAPI
import HubCore
import HubFixtures
import Testing
@testable import HubStore

@Suite("Outbox")
struct OutboxTests {
    let location = StorageLocation.temporary()

    func mock() -> MockHubClient {
        var options = MockOptions.fixed
        options.latency = .zero
        return MockHubClient(options: options)
    }

    func reminder(_ title: String, key: String) -> RequestDescriptor {
        var endpoint = Routes.Reminders.create(ReminderForm(title: title, on: "2026-11-28 09:00"))
        endpoint = endpoint.idempotencyKey(key)
        return endpoint.descriptor
    }

    @Test("Entries survive a relaunch, in order, with their idempotency keys")
    func persistence() async throws {
        let outbox = Outbox(location: location)
        try await outbox.enqueue(reminder("Un", key: "k-1"), label: "Rappel « Un »")
        try await outbox.enqueue(Routes.Reminders.done("2026-11-20-appeler-le-comptable").descriptor, label: "Fait")
        let again = Outbox(location: location)
        let entries = await again.all
        #expect(entries.map(\.label) == ["Rappel « Un »", "Fait"])
        #expect(entries.first?.idempotencyKey == "k-1")
        #expect(entries.first?.method == .post)
        let file = try String(decoding: Data(contentsOf: location.outbox), as: UTF8.self)
        #expect(file.contains(#""idempotency_key":"k-1""#) && file.contains(#""created_at""#))
    }

    @Test("A flush sends every entry in order and empties the queue")
    func flush() async throws {
        let client = mock()
        let outbox = Outbox(location: location)
        try await outbox.enqueue(reminder("Un", key: "k-1"), label: "Un")
        try await outbox.enqueue(reminder("Deux", key: "k-2"), label: "Deux")
        let result = await outbox.flush(using: client)
        #expect(result.sent.map(\.label) == ["Un", "Deux"])
        #expect(result.stoppedBy == nil)
        #expect(await outbox.all.isEmpty)
        let sent = await client.recordedRequests().filter { $0.method == "POST" }
        #expect(sent.map { $0.headers["Idempotency-Key"] } == ["k-1", "k-2"])
    }

    @Test("Offline stops the flush and keeps the order; a replay never creates twice")
    func offline() async throws {
        let client = mock()
        let outbox = Outbox(location: location)
        try await outbox.enqueue(reminder("Un", key: "k-1"), label: "Un")
        try await outbox.enqueue(reminder("Deux", key: "k-2"), label: "Deux")
        await client.setOffline(true)
        let first = await outbox.flush(using: client)
        #expect(first.stoppedBy == .offline)
        #expect(first.sent.isEmpty)
        #expect(await outbox.all.map(\.attempts) == [1, 0])

        await client.setOffline(false)
        _ = await outbox.flush(using: client)
        _ = try await client.perform(reminder("Un", key: "k-1"))
        let titles = try await client.send(Routes.Reminders.list()).reminders.map(\.title)
        #expect(titles.filter { $0 == "Un" }.count == 1)
    }

    @Test("A refused write is marked failed, the rest goes on; retry and abandon")
    func refused() async throws {
        let client = mock()
        let outbox = Outbox(location: location)
        let missing = try await outbox.enqueue(Routes.Reminders.done("nope").descriptor, label: "Fait : nope")
        try await outbox.enqueue(reminder("Deux", key: "k-2"), label: "Deux")
        let result = await outbox.flush(using: client)
        #expect(result.failed.map(\.label) == ["Fait : nope"])
        #expect(result.sent.map(\.label) == ["Deux"])
        let failed = try #require(await outbox.failed.first)
        #expect(failed.failure?.code == "not_found" && failed.failure?.status == 404)
        #expect(await outbox.pending.isEmpty)

        try await outbox.retry(missing.id)
        #expect(await outbox.pending.map(\.id) == [missing.id])
        try await outbox.abandon(missing.id)
        #expect(await outbox.all.isEmpty)
    }

    @Test("A bare proxy 502 while the agent restarts keeps the entry queued")
    func proxyAnswer() async throws {
        let client = mock()
        await client.fail("POST /reminders", with: .server(status: 502, code: nil, detail: nil))
        let outbox = Outbox(location: location)
        try await outbox.enqueue(reminder("Un", key: "k-1"), label: "Un")
        let result = await outbox.flush(using: client)
        #expect(result.stoppedBy == .server(status: 502, code: nil, detail: nil))
        #expect(await outbox.pending.count == 1)
    }

    @Test("An entry this build cannot read stays in the file, the others are read and sent")
    func unknownEntryKept() async throws {
        let outbox = Outbox(location: location)
        try await outbox.enqueue(reminder("Un", key: "k-1"), label: "Un")
        var list = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: location.outbox)) as? [Any])
        list.insert(["id": "from-a-newer-build", "method": "TELEPORT", "path": "/later"], at: 0)
        try JSONSerialization.data(withJSONObject: list).write(to: location.outbox)

        let reread = Outbox(location: location)
        #expect(await reread.all.map(\.label) == ["Un"])
        try await reread.enqueue(Routes.Reminders.done("2026-11-20-appeler-le-comptable").descriptor, label: "Fait")
        let result = await reread.flush(using: mock())
        #expect(result.sent.map(\.label) == ["Un", "Fait"])
        let file = try String(decoding: Data(contentsOf: location.outbox), as: UTF8.self)
        #expect(file.contains("from-a-newer-build"))
    }

    @Test("A file that does not parse is moved aside before the next write, never overwritten")
    func corruptFileMovedAside() async throws {
        try FileManager.default.createDirectory(at: location.state, withIntermediateDirectories: true)
        try Data("[{\"id\": \"half a wri".utf8).write(to: location.outbox)
        let outbox = Outbox(location: location)
        #expect(await outbox.all.isEmpty)
        try await outbox.enqueue(Routes.Reminders.done("x").descriptor, label: "Fait")
        #expect(try String(decoding: Data(contentsOf: location.corruptOutbox), as: UTF8.self).hasPrefix("[{\"id\": \"half"))
        #expect(await Outbox(location: location).all.map(\.label) == ["Fait"])
    }

    @Test("A file that exists but cannot be read is not written over")
    func unreadableFileKept() async throws {
        try FileManager.default.createDirectory(at: location.outbox, withIntermediateDirectories: true)
        let outbox = Outbox(location: location)
        await #expect(throws: Outbox.StorageError.unreadable) {
            try await outbox.enqueue(Routes.Reminders.done("x").descriptor, label: "Fait")
        }
        var isFolder: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: location.outbox.path, isDirectory: &isFolder) && isFolder.boolValue)
    }

    @Test("A meal photo waits in its own file, out of the list, and goes once sent")
    func largeBodyOutOfLine() async throws {
        let photo = Data(repeating: 0xFF, count: 200_000)
        let meal = MealIn(date: Fixtures.today, time: LocalTime(hour: 12, minute: 40), moment: .lunch, text: "Soupe", photo: .jpeg(photo))
        let descriptor = Routes.Meals.create(meal).idempotencyKey("k-meal").descriptor
        let outbox = Outbox(location: location)
        let entry = try await outbox.enqueue(descriptor, label: "Repas de 12:40")
        #expect(entry.body == nil && entry.bodyFile == "\(entry.id).body")
        #expect(StoredFile.size(location.outbox) < 2_000)
        let bodyURL = location.outboxBodies.appending(path: "\(entry.id).body")
        #expect(try Data(contentsOf: bodyURL) == descriptor.body)
        #expect(try await Outbox(location: location).request(for: entry).body == descriptor.body)

        let result = await outbox.flush(using: mock())
        #expect(result.sent.map(\.id) == [entry.id])
        #expect(!FileManager.default.fileExists(atPath: bodyURL.path))

        let abandoned = try await outbox.enqueue(descriptor, label: "Repas de 12:40")
        try await outbox.abandon(abandoned.id)
        #expect(StoredFile.contents(of: location.outboxBodies).isEmpty)
    }
}
