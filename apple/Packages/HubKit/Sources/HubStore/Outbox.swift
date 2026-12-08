import Foundation
import HubAPI
import HubCore

/// Writes that could not reach the hub, sent again in order (ARCHITECTURE §5, "Outbox").
///
/// Flushed at launch, when a network path appears (`OutboxRelay`) and after any successful
/// request (`Repository`). A connectivity failure keeps the entry and stops the flush, so the
/// order holds; an answer the hub refused (a `4xx` other than `408` and `429`) marks the entry
/// failed, for "Réessayer" and "Abandonner" in Réglages › Données; a `401` stops everything.
///
/// The file is shared: a notification or widget action that cannot reach the hub queues its
/// write here from its own process. Every change re-reads the file first, so no process drops
/// another's entry, and posts a Darwin notification that makes the other processes' outboxes
/// re-read it and publish the change to `updates()`. A suspended app misses that notification:
/// it reads `all` again when its scene becomes active. Only the app flushes (`flushesHere`):
/// two processes sending one queue would send each entry twice, and the guard against a second
/// flush only holds within a process. No lock file is held across processes instead: iOS kills
/// a process suspended while it holds a file lock in an App Group container.
///
/// An entry the build cannot decode (an older or newer build wrote it) is kept in the file as
/// it is, at its place in the queue, and a file that does not parse at all is moved to
/// `outbox.corrupt.json` before the next write (`hasCorruptCopy`), so a queued write is never
/// overwritten silently. A body over
/// `inlineBodyLimit` (a meal photo) is kept in `State/outbox/<id>.body`, out of the list that
/// every change reads and writes.
public actor Outbox {
    public struct Entry: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var idempotencyKey: String?
        public var method: HTTPMethod
        public var path: String
        public var query: [QueryItem]
        /// The body when it is small; a large one is in `bodyFile`, read only to send it.
        public var body: Data?
        /// The file under `StorageLocation.outboxBodies` that holds a large body.
        public var bodyFile: String?
        public var ifMatch: String?
        public var timeoutSeconds: Double
        public var createdAt: Date
        public var attempts: Int
        /// French, for the outbox screen: "Séance du 24 nov.", "Repas de 12:40".
        public var label: String
        public var failure: Failure?

        public var isFailed: Bool { failure != nil }

        /// The request with the inline body only: a large body (`bodyFile`) is left out.
        @available(*, deprecated, message: "Use Outbox.request(for:), which reads a large body back from its file.")
        public var request: RequestDescriptor {
            RequestDescriptor(
                method: method, path: path, query: query, body: body, ifMatch: ifMatch,
                idempotencyKey: idempotencyKey, timeoutSeconds: timeoutSeconds)
        }

        enum CodingKeys: String, CodingKey {
            case id, method, path, query, body, label, attempts, failure
            case idempotencyKey = "idempotency_key"
            case bodyFile = "body_file"
            case ifMatch = "if_match"
            case timeoutSeconds = "timeout_seconds"
            case createdAt = "created_at"
        }
    }

    public struct Failure: Codable, Sendable, Hashable {
        /// The API's `code` (`invalid`, `not_found`…), for `ErrorCopy`.
        public var code: String
        public var status: Int?
        public var at: Date
    }

    public struct FlushResult: Sendable, Hashable {
        public var sent: [Entry] = []
        public var failed: [Entry] = []
        /// The flush stopped early: no network, the hub restarting, or the pairing revoked.
        public var stoppedBy: APIError?

        /// Nothing was tried: no pending entry, or a process that does not flush.
        public var isEmpty: Bool { sent.isEmpty && failed.isEmpty && stoppedBy == nil }
        /// The flush met a `401`: the app shows the revoked banner (DESIGN §9.2). A device that
        /// was never paired (`notPaired`) also stops the flush but is not a revocation.
        public var revokedPairing: Bool { stoppedBy == .unauthorized }
    }

    /// `outbox.json` exists but cannot be read now: nothing is written over it.
    public typealias StorageError = SharedStateError

    /// Bodies up to this size stay in `outbox.json`.
    public static let inlineBodyLimit = 64 * 1024

    /// Whether this process sends the queue: the app does, an app extension only queues. When
    /// false, every flush is a no-op and `OutboxRelay` does not start.
    public nonisolated let flushesHere: Bool

    private let location: StorageLocation
    private let file: SharedFile
    private let observer: SharedFileObserver
    private var entries: [Entry]
    private var stamp: SharedFile.Stamp?
    private var running: Task<FlushResult, Never>?
    private var stalledOnNetwork = false
    private var entryWatchers: [UUID: AsyncStream<[Entry]>.Continuation] = [:]
    private var flushWatchers: [UUID: AsyncStream<FlushResult>.Continuation] = [:]

    public init(location: StorageLocation, flushesHere: Bool = Outbox.flushesByDefault) {
        self.flushesHere = flushesHere
        self.location = location
        file = SharedFile(url: location.outbox, in: location)
        observer = SharedFileObserver(name: file.notification)
        let now = file.stamp
        if let read = Self.contents(of: file.read(), at: location.outbox) {
            stamp = now
            entries = read.entries
        } else {
            entries = []
        }
        observer.start { [weak self] in
            Task { await self?.reloadIfChanged() }
        }
    }

    /// The app flushes; a widget or notification extension, whose bundle is an `.appex`, does not.
    public static var flushesByDefault: Bool {
        Bundle.main.bundleURL.pathExtension != "appex"
    }

    public var all: [Entry] {
        reloadIfChanged()
        return entries
    }

    public var pending: [Entry] { all.filter { !$0.isFailed } }
    public var failed: [Entry] { all.filter(\.isFailed) }

    /// A write to `path` is still waiting to be sent: the row it changed shows the
    /// `arrow.triangle.2.circlepath` mark and "En attente d'envoi" (DESIGN §10). A write the hub
    /// refused is not pending: see `isFailed(_:)`.
    public func isPending(_ path: String) -> Bool {
        pending.contains { $0.path == path }
    }

    /// A write to `path` was refused and waits for "Réessayer" or "Abandonner".
    public func isFailed(_ path: String) -> Bool {
        failed.contains { $0.path == path }
    }

    /// The entry `Repository.send` returned as `.queued`, while it is still in the queue: how a
    /// queued create (`POST /reminders`, `POST /meals`) is tied to its optimistic row, which has
    /// no path of its own yet. `nil` once it was sent or abandoned.
    public func entry(id: String) -> Entry? {
        all.first { $0.id == id }
    }

    /// A pending write touches the same item as `path` (`/reminders/<id>/done` and
    /// `/reminders/<id>/restore` share `/reminders/<id>`, `/dev/prs/<id>/ack` and
    /// `/dev/prs/<id>/read` share `/dev/prs/<id>`).
    public func hasPending(sameItemAs path: String) -> Bool {
        pending.contains { Self.sameItem($0.path, path) }
    }

    /// The `/dev/...` routes name their kind in two segments. A bulk route of one kind
    /// (`/dev/prs/ack-all`, `DELETE /dev/issues`) touches every item of that kind;
    /// `/dev/news/read` touches the PRs, the issues and the runs alike.
    static func sameItem(_ a: String, _ b: String) -> Bool {
        let (first, second) = (item(of: a), item(of: b))
        if first == second { return true }
        guard first.first == "dev", second.first == "dev" else { return false }
        if first.dropFirst().first == "news" || second.dropFirst().first == "news" { return true }
        guard first.prefix(2) == second.prefix(2) else { return false }
        return isBulk(first) || isBulk(second)
    }

    private static func item(of path: String) -> [Substring] {
        let segments = path.split(separator: "/")
        return Array(segments.prefix(segments.first == "dev" ? 3 : 2))
    }

    private static func isBulk(_ devItem: [Substring]) -> Bool {
        devItem.count < 3 || devItem.last?.hasSuffix("-all") == true
    }

    /// The request to send for `entry`, its large body read back from its own file. Throws
    /// `CocoaError(.fileReadNoSuchFile)` when that file is gone, another error when it cannot
    /// be read now.
    public func request(for entry: Entry) throws -> RequestDescriptor {
        var body = entry.body
        if let name = entry.bodyFile {
            body = try Data(contentsOf: location.outboxBodies.appending(path: name))
        }
        return RequestDescriptor(
            method: entry.method, path: entry.path, query: entry.query, body: body, ifMatch: entry.ifMatch,
            idempotencyKey: entry.idempotencyKey, timeoutSeconds: entry.timeoutSeconds)
    }

    private static func isMissingFile(_ error: any Error) -> Bool {
        if let cocoa = error as? CocoaError { return cocoa.code == .fileReadNoSuchFile || cocoa.code == .fileNoSuchFile }
        return (error as NSError).domain == NSPOSIXErrorDomain && (error as NSError).code == Int(ENOENT)
    }

    /// Writes that no longer parsed were moved to `outbox.corrupt.json`: Réglages › Données says
    /// so, since they are no longer in the queue.
    public nonisolated var hasCorruptCopy: Bool {
        FileManager.default.fileExists(atPath: location.corruptOutbox.path)
    }

    /// Removes the body files no entry names: a process killed between writing the body and
    /// writing the list leaves one behind. A file younger than `grace` is kept, since another
    /// process may be queuing its entry right now. Returns the names removed.
    @discardableResult
    public func removeOrphanBodies(now: Date = Date(), grace: TimeInterval = 3600) -> [String] {
        let read = file.read()
        guard let contents = Self.contents(of: read, at: file.url) else { return [] }
        let named = Set(contents.entries.compactMap(\.bodyFile) + contents.unknown.compactMap {
            ($0.element as? [String: Any])?["body_file"] as? String
        })
        var removed: [String] = []
        for url in StoredFile.contents(of: location.outboxBodies) {
            let name = url.lastPathComponent
            guard !named.contains(name), now.timeIntervalSince(StoredFile.lastUse(url)) > grace else { continue }
            StoredFile.remove(url)
            removed.append(name)
        }
        return removed
    }

    /// Queues a write. A creating `POST` keeps the idempotency key it was first sent with, so a
    /// replay after a lost answer never creates the item twice.
    @discardableResult
    public func enqueue(_ request: RequestDescriptor, label: String, at date: Date = Date()) throws -> Entry {
        let id = UUID().uuidString.lowercased()
        var entry = Entry(
            id: id, idempotencyKey: request.idempotencyKey, method: request.method,
            path: request.path, query: request.query, body: request.body, bodyFile: nil, ifMatch: request.ifMatch,
            timeoutSeconds: request.timeoutSeconds, createdAt: date, attempts: 0, label: label, failure: nil)
        if let body = request.body, body.count > Self.inlineBodyLimit {
            let name = "\(id).body"
            try StoredFile.write(body, to: location.outboxBodies.appending(path: name))
            entry.body = nil
            entry.bodyFile = name
        }
        do {
            try mutate { $0.append(entry) }
        } catch {
            if let name = entry.bodyFile { StoredFile.remove(location.outboxBodies.appending(path: name)) }
            throw error
        }
        return entry
    }

    /// Sends the pending entries in order, entries queued meanwhile by another process
    /// included. While a flush runs, this call waits for it and returns its result. A process
    /// that does not flush gets an empty result.
    public func flush(
        using client: any HubClientProtocol, at now: @escaping @Sendable () -> Date = { Date() }
    ) async -> FlushResult {
        guard flushesHere else { return FlushResult() }
        if let running { return await running.value }
        return await startFlush(using: client, at: now).value
    }

    /// The flush that `Repository` starts after a request succeeded: nothing happens when the
    /// queue holds no pending entry or a flush is already running.
    @discardableResult
    public func flushIfPending(using client: any HubClientProtocol) async -> FlushResult {
        guard flushesHere, running == nil, !pending.isEmpty else { return FlushResult() }
        return await flush(using: client)
    }

    /// Waits for the flush in progress, then sends what is still pending, entries queued
    /// meanwhile included, so a new write can go after the queued ones. Returns the last flush:
    /// its `stoppedBy` says the queue could not be emptied. A flush that took no entry out of the
    /// pending list ends the drain, so it never sends the same entry over and over.
    public func drain(using client: any HubClientProtocol) async -> FlushResult {
        guard flushesHere else { return FlushResult() }
        var last = FlushResult()
        while true {
            if let running {
                last = await running.value
                if last.stoppedBy != nil { return last }
                continue
            }
            let before = Set(pending.map(\.id))
            guard !before.isEmpty else { return last }
            last = await startFlush(using: client, at: { Date() }).value
            if last.stoppedBy != nil || before.isSubset(of: Set(pending.map(\.id))) { return last }
        }
    }

    /// The last flush of this process stopped for want of a network and entries still wait:
    /// the relay flushes on the next usable path even if it never saw the path go away.
    var isStalledOnNetwork: Bool {
        stalledOnNetwork && !pending.isEmpty
    }

    private func startFlush(
        using client: any HubClientProtocol, at now: @escaping @Sendable () -> Date
    ) -> Task<FlushResult, Never> {
        let task = Task { await self.sendPending(using: client, at: now) }
        running = task
        return task
    }

    private func sendPending(using client: any HubClientProtocol, at now: @Sendable () -> Date) async -> FlushResult {
        defer { running = nil }
        let result = await sendEach(using: client, at: now)
        stalledOnNetwork = result.stoppedBy?.queuesWrite == true
        if !result.isEmpty { publish(result) }
        return result
    }

    private func sendEach(using client: any HubClientProtocol, at now: @Sendable () -> Date) async -> FlushResult {
        var result = FlushResult()
        var tried: Set<String> = []
        while let next = pending.first(where: { !tried.contains($0.id) }) {
            tried.insert(next.id)
            try? mutate { entries in
                if let index = entries.firstIndex(where: { $0.id == next.id }) { entries[index].attempts += 1 }
            }
            var sent = next
            sent.attempts += 1
            var failure: Failure?
            var descriptor: RequestDescriptor?
            do {
                descriptor = try request(for: next)
            } catch where Self.isMissingFile(error) {
                // The body file is gone: the write can never be sent as it was queued.
                failure = Failure(code: "invalid", status: nil, at: now())
            } catch {
                result.stoppedBy = .transport(description: "outbox body: \(error)")
                return result
            }
            do {
                if let descriptor { _ = try await client.perform(descriptor) }
            } catch {
                switch error.disposition {
                case .failed:
                    failure = Failure(code: error.code, status: error.status, at: now())
                case .retryLater, .stop:
                    result.stoppedBy = error
                    return result
                }
            }
            if let failure {
                sent.failure = failure
                try? mutate { entries in
                    if let index = entries.firstIndex(where: { $0.id == next.id }) { entries[index].failure = failure }
                }
                result.failed.append(sent)
                continue
            }
            do {
                try mutate { $0.removeAll { $0.id == next.id } }
            } catch {
                // The hub has the write but the file still holds it (full disk, read-only
                // folder): going on would send it again on every flush.
                result.stoppedBy = .transport(description: "outbox: \(error)")
                return result
            }
            result.sent.append(sent)
        }
        return result
    }

    /// "Réessayer": the entry goes back in the queue, at its end. The writes queued after it on
    /// the same item were sent meanwhile, so it is sent after them, as the outbox screen shows.
    public func retry(_ id: String) throws {
        try mutate { entries in
            guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
            var entry = entries.remove(at: index)
            entry.failure = nil
            entries.append(entry)
        }
    }

    /// "Abandonner": the write is dropped.
    public func abandon(_ id: String) throws {
        try mutate { $0.removeAll { $0.id == id } }
    }

    /// Unpairing: every entry goes, the ones this build cannot read and the bodies included.
    public func removeAll() throws {
        stamp = try file.update { _ in nil }
        StoredFile.remove(location.outboxBodies)
        StoredFile.remove(location.corruptOutbox)
        if !entries.isEmpty {
            entries = []
            notify()
        }
    }

    // MARK: Watching

    /// The queue now, then after every change, another process's included: the outbox screen
    /// and the pending marks.
    public func updates() -> AsyncStream<[Entry]> {
        let (stream, continuation) = AsyncStream.makeStream(of: [Entry].self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        entryWatchers[id] = continuation
        continuation.yield(all)
        continuation.onTermination = { [weak self] _ in
            Task { await self?.stopWatching(id) }
        }
        return stream
    }

    /// Every flush that tried something, whoever started it: the app refreshes what was sent
    /// and shows the unpaired banner on a `401`.
    public func flushes() -> AsyncStream<FlushResult> {
        let (stream, continuation) = AsyncStream.makeStream(of: FlushResult.self, bufferingPolicy: .bufferingNewest(4))
        let id = UUID()
        flushWatchers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.stopWatching(id) }
        }
        return stream
    }

    private func stopWatching(_ id: UUID) {
        entryWatchers[id] = nil
        flushWatchers[id] = nil
    }

    private func publish(_ result: FlushResult) {
        for watcher in flushWatchers.values { watcher.yield(result) }
    }

    // MARK: File

    /// What `outbox.json` holds: the entries this build reads, and the elements it cannot
    /// decode, kept as JSON so a write never drops them.
    struct Contents {
        var entries: [Entry] = []
        /// Each with the ids of the known entries that followed it in the file, so it is written
        /// back in front of them, at its place in the queue.
        var unknown: [(ahead: Set<String>, element: Any)] = []
    }

    /// `nil` when the file is there but cannot be read or does not parse as a list.
    static func contents(of data: Data?, at url: URL) -> Contents? {
        guard let data else {
            return FileManager.default.fileExists(atPath: url.path) ? nil : Contents()
        }
        if let entries = try? HubJSON.decoder().decode([Entry].self, from: data) {
            return Contents(entries: entries)
        }
        guard let list = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return nil }
        var contents = Contents()
        let decoder = HubJSON.decoder()
        var following: Set<String> = []
        for element in list.reversed() {
            if let one = try? JSONSerialization.data(withJSONObject: element, options: .fragmentsAllowed),
                let entry = try? decoder.decode(Entry.self, from: one)
            {
                contents.entries.insert(entry, at: 0)
                following.insert(entry.id)
            } else {
                contents.unknown.insert((following, element), at: 0)
            }
        }
        return contents
    }

    /// An unknown element goes back in front of the first known entry that followed it in the
    /// file, or at the end when all of those are gone.
    static func encode(_ contents: Contents) throws -> Data {
        let known = try HubJSON.encoder().encode(contents.entries)
        guard !contents.unknown.isEmpty else { return known }
        let decoded = try JSONSerialization.jsonObject(with: known) as? [Any] ?? []
        var unknown = contents.unknown
        var merged: [Any] = []
        for (entry, json) in zip(contents.entries, decoded) {
            let due = unknown.filter { $0.ahead.contains(entry.id) }
            merged += due.map(\.element)
            unknown.removeAll { $0.ahead.contains(entry.id) }
            merged.append(json)
        }
        merged += unknown.map(\.element)
        return try JSONSerialization.data(withJSONObject: merged)
    }

    private func mutate(_ change: (inout [Entry]) -> Void) throws {
        var before: [Entry] = []
        var next: [Entry] = []
        let url = file.url
        let corrupt = location.corruptOutbox
        let written = try file.update { data in
            var current: Contents
            if let read = Self.contents(of: data, at: url) {
                current = read
            } else if data == nil {
                throw StorageError.unreadable
            } else {
                StoredFile.remove(corrupt)
                try FileManager.default.copyItem(at: url, to: corrupt)
                current = Contents()
            }
            before = current.entries
            change(&current.entries)
            next = current.entries
            return try Self.encode(current)
        }
        let kept = Set(next.map(\.id))
        for gone in before where !kept.contains(gone.id) {
            if let name = gone.bodyFile { StoredFile.remove(location.outboxBodies.appending(path: name)) }
        }
        let changed = next != entries
        entries = next
        stamp = written
        if changed { notify() }
    }

    private func reloadIfChanged() {
        let now = file.stamp
        guard now != stamp else { return }
        guard let reread = Self.contents(of: file.read(), at: file.url) else { return }
        stamp = now
        guard reread.entries != entries else { return }
        entries = reread.entries
        notify()
    }

    private func notify() {
        for watcher in entryWatchers.values { watcher.yield(entries) }
    }
}
