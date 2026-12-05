import Foundation
import HubAPI
import HubCore
import HubStore

/// The writes an intent could not deliver (a "Fait" tapped offline in a widget, a reminder
/// dictated to Siri with no network), kept apart from the app's `Outbox`.
///
/// `Outbox` and `PreferencesStore` load their file once and keep it in memory, so a second
/// copy of them in the widget extension would overwrite, or be overwritten by, the app's copy
/// of the same App Group file. Intents therefore never touch them: they queue here, in a file
/// of their own guarded by a lock, and the app moves these entries into its outbox when it
/// becomes active (`importInto(_:)`, called by A7). The extension also retries them itself at
/// each widget reload, so they leave even if the app is not opened.
public struct PendingWrites: Sendable {
    public struct Entry: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var request: RequestDescriptor
        /// French, as the outbox screen shows it: "Rappel fait : Arroser les plantes".
        public var label: String
        public var createdAt: Date
        /// A "Fait": the reminder stays out of the widgets for as long as the entry waits.
        public var completesReminder: String?
    }

    public enum Delivery<Response: Sendable>: Sendable {
        case sent(Response)
        case pending(Entry)
    }

    private let file: URL
    private let lockFile: URL

    public init(directory: URL) {
        file = directory.appending(path: "pending-intent-writes.json")
        lockFile = directory.appending(path: "pending-intent-writes.lock")
    }

    /// The App Group's list, or nil outside the App Group (tests use their own folder).
    public static var shared: PendingWrites? {
        StorageLocation.shared().map { PendingWrites(directory: $0.root) }
    }

    public var entries: [Entry] {
        withLock(wait: true) { read() } ?? []
    }

    /// The reminders ticked off whose write is still waiting.
    public var completedReminders: Set<String> {
        Set(entries.compactMap(\.completesReminder))
    }

    /// Sends `endpoint` after the entries already waiting, so two writes to one item keep
    /// their order; a connectivity failure queues it. Any other failure throws.
    public func send<Response: Sendable>(
        _ endpoint: Endpoint<Response>, label: String, completesReminder: String? = nil,
        client: any HubClientProtocol, now: Date = Date()
    ) async throws(APIError) -> Delivery<Response> {
        _ = await flush(using: client)
        if !entries.isEmpty {
            return .pending(append(endpoint.descriptor, label: label, completesReminder: completesReminder, now: now))
        }
        do {
            return .sent(try await client.send(endpoint))
        } catch where error.queuesWrite {
            return .pending(append(endpoint.descriptor, label: label, completesReminder: completesReminder, now: now))
        }
    }

    /// Sends the waiting entries in order; stops at the first connectivity failure. An entry
    /// the hub refuses is dropped: the app's data screen cannot show it, and retrying it would
    /// only fail again. Returns how many left the list.
    @discardableResult
    public func flush(using client: any HubClientProtocol) async -> Int {
        var delivered = 0
        while let entry = withLock(wait: true, { read().first }) ?? nil {
            do {
                _ = try await client.perform(entry.request)
            } catch {
                if error.disposition != .failed { break }
            }
            remove(entry.id)
            delivered += 1
        }
        return delivered
    }

    /// Moves every entry into the app's outbox, oldest first, and empties the list. Called by
    /// the app when it becomes active; a list busy in the extension is left for next time.
    @discardableResult
    public func importInto(_ outbox: Outbox) async -> Int {
        guard let taken = withLock(wait: false, { () -> [Entry] in
            let all = read()
            write([])
            return all
        }) else { return 0 }
        for entry in taken {
            _ = try? await outbox.enqueue(entry.request, label: entry.label, at: entry.createdAt)
        }
        return taken.count
    }

    public func removeAll() {
        _ = withLock(wait: true) { write([]) }
    }

    private func append(_ request: RequestDescriptor, label: String, completesReminder: String?, now: Date) -> Entry {
        let entry = Entry(
            id: UUID().uuidString.lowercased(), request: request, label: label, createdAt: now,
            completesReminder: completesReminder)
        _ = withLock(wait: true) { write(read() + [entry]) }
        return entry
    }

    private func remove(_ id: String) {
        _ = withLock(wait: true) { write(read().filter { $0.id != id }) }
    }

    private func read() -> [Entry] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? HubJSON.decoder().decode([Entry].self, from: data)) ?? []
    }

    private func write(_ entries: [Entry]) {
        guard let data = try? HubJSON.encoder().encode(entries) else { return }
        try? data.write(to: file, options: .atomic)
    }

    /// `flock` on a lock file beside the list: it holds across the app and its extensions.
    private func withLock<T>(wait: Bool, _ body: () -> T) -> T? {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(lockFile.path, O_CREAT | O_RDWR, 0o644)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX | (wait ? 0 : LOCK_NB)) == 0 else { return nil }
        defer { flock(descriptor, LOCK_UN) }
        return body()
    }
}
