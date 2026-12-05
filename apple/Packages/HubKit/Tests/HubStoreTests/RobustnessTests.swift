import Foundation
import HubAPI
import HubCore
import HubFixtures
import Testing
@testable import HubStore

@Suite("Unreadable files, stale handles and queue order")
struct RobustnessTests {
    let location = StorageLocation.temporary()

    func mock() -> MockHubClient {
        var options = MockOptions.fixed
        options.latency = .zero
        return MockHubClient(options: options)
    }

    /// Puts a folder where the file was: it exists, but reading it fails.
    func makeUnreadable(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    @Test("Local state that cannot be read keeps the last value and is not written over")
    func unreadableLocal() async throws {
        let state = LocalState(location: location)
        let run = RunState(session: 0, index: 2, done: [1], startedAt: Fixtures.now)
        try await state.saveRun(run, for: "g")
        try makeUnreadable(location.localState)

        #expect(await state.value.runs["g"] == run)
        await #expect(throws: SharedStateError.unreadable) { try await state.saveChecks([1], for: "g") }
        var isFolder: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: location.localState.path, isDirectory: &isFolder) && isFolder.boolValue)
        await #expect(throws: SharedStateError.unreadable) { try await LocalState(location: location).saveChecks([1], for: "g") }
    }

    @Test("Preferences that cannot be read keep the last value and are not written over")
    func unreadablePreferences() async throws {
        let store = PreferencesStore(location: location)
        try await store.update { $0.scope = .perso }
        try makeUnreadable(location.preferences)

        #expect(await store.value.scope == .perso)
        await #expect(throws: SharedStateError.unreadable) { try await store.update { $0.sound = false } }
        #expect(await store.value.scope == .perso)
    }

    @Test("A timer or run change starts from the file, not from an older board")
    func transactionalLocal() async throws {
        let app = LocalState(location: location)
        let widget = LocalState(location: location)
        try await app.updateTimers { _ = $0.start(key: "riz", label: "Riz", guide: "g", seconds: 600, at: Fixtures.now) }
        try await widget.updateTimers { _ = $0.start(key: "pates", label: "Pâtes", guide: "g", seconds: 480, at: Fixtures.now) }
        let board = try await app.updateTimers { $0.remove("riz") }
        #expect(board.timers.map(\.key) == ["pates"])

        try await app.saveRun(RunState(session: 0, index: 0, done: [], startedAt: Fixtures.now), for: "g")
        try await widget.updateRun(for: "g") { $0?.index = 4 }
        let run = try await app.updateRun(for: "g") { $0?.done.insert(0) }
        #expect(run?.index == 4 && run?.done == [0])
    }

    @Test("An entry this build cannot read keeps its place in the queue")
    func unknownKeepsItsPlace() async throws {
        let outbox = Outbox(location: location)
        let first = try await outbox.enqueue(Routes.Reminders.done("a").descriptor, label: "A")
        try await outbox.enqueue(Routes.Reminders.done("b").descriptor, label: "B")
        var list = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: location.outbox)) as? [Any])
        list.insert(["id": "from-a-newer-build", "method": "TELEPORT", "path": "/later"], at: 1)
        try JSONSerialization.data(withJSONObject: list).write(to: location.outbox)

        let reread = Outbox(location: location)
        try await reread.abandon(first.id)
        try await reread.enqueue(Routes.Reminders.done("c").descriptor, label: "C")
        let saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: location.outbox)) as? [[String: Any]])
        #expect(saved.map { $0["label"] as? String ?? $0["id"] as? String } == ["from-a-newer-build", "B", "C"])
    }

    @Test("A body file gone fails its entry; one that cannot be read stops the flush")
    func bodyReadErrors() async throws {
        let photo = Data(repeating: 0xFF, count: 200_000)
        let meal = MealIn(date: Fixtures.today, time: LocalTime(hour: 12, minute: 40), moment: .lunch, text: "Soupe", photo: .jpeg(photo))
        let descriptor = Routes.Meals.create(meal).idempotencyKey("k-meal").descriptor
        let outbox = Outbox(location: location)
        let entry = try await outbox.enqueue(descriptor, label: "Repas")
        let bodyURL = location.outboxBodies.appending(path: "\(entry.id).body")

        try makeUnreadable(bodyURL)
        let stopped = await outbox.flush(using: mock())
        #expect(stopped.stoppedBy != nil && stopped.failed.isEmpty)
        #expect(await outbox.pending.map(\.id) == [entry.id])

        try FileManager.default.removeItem(at: bodyURL)
        let failed = await outbox.flush(using: mock())
        #expect(failed.failed.map(\.id) == [entry.id])
        #expect(failed.failed.first?.failure?.code == "invalid")
    }

    @Test("Body files no entry names are swept once they are old enough")
    func orphanBodies() async throws {
        let photo = Data(repeating: 0xFF, count: 200_000)
        let meal = MealIn(date: Fixtures.today, time: LocalTime(hour: 12, minute: 40), moment: .lunch, text: "Soupe", photo: .jpeg(photo))
        let outbox = Outbox(location: location)
        let entry = try await outbox.enqueue(Routes.Meals.create(meal).descriptor, label: "Repas")
        let orphan = location.outboxBodies.appending(path: "orphan.body")
        try Data("x".utf8).write(to: orphan)

        #expect(await outbox.removeOrphanBodies(now: Date()).isEmpty, "a fresh file may belong to an entry being queued")
        let later = Date().addingTimeInterval(7200)
        #expect(await outbox.removeOrphanBodies(now: later) == ["orphan.body"])
        #expect(FileManager.default.fileExists(atPath: location.outboxBodies.appending(path: "\(entry.id).body").path))
    }

    @Test("A corrupt outbox moved aside is reported")
    func corruptCopyFlag() async throws {
        let outbox = Outbox(location: location)
        #expect(!outbox.hasCorruptCopy)
        try FileManager.default.createDirectory(at: location.state, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: location.outbox)
        try await outbox.enqueue(Routes.Reminders.done("x").descriptor, label: "Fait")
        #expect(outbox.hasCorruptCopy)
        try await outbox.removeAll()
        #expect(!outbox.hasCorruptCopy)
    }

    @Test("A retried entry goes to the end of the queue")
    func retryGoesLast() async throws {
        let outbox = Outbox(location: location)
        let refused = try await outbox.enqueue(Routes.Reminders.done("nope").descriptor, label: "Refusé")
        _ = await outbox.flush(using: mock())
        let offline = mock()
        await offline.setOffline(true)
        let later = try await outbox.enqueue(Routes.Reminders.done("2026-11-20-appeler-le-comptable").descriptor, label: "Fait")
        _ = await outbox.flush(using: offline)
        try await outbox.retry(refused.id)
        #expect(await outbox.pending.map(\.id) == [later.id, refused.id])
    }

    @Test("Only the App Group container posts the App Group's notification names")
    func notificationNames() {
        let temporary = location.notificationName(for: location.outbox)
        #expect(!temporary.hasPrefix(StorageLocation.appGroup))
        #expect(temporary == StorageLocation(root: location.root).notificationName(for: location.outbox))
        let shared = StorageLocation(root: location.root, group: StorageLocation.appGroup)
        #expect(shared.notificationName(for: shared.outbox) == "\(StorageLocation.appGroup).changed.outbox.json")
    }
}
