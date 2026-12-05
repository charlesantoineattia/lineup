import Foundation
import notify
import os

/// Where the app keeps its files (ARCHITECTURE §5): the App Group container, shared with the
/// widget and notification extensions, or any folder in tests and previews.
///
/// ```
/// Cache/snapshots/<key>.json   Cache/images/<name>
/// State/outbox.json            State/outbox/<id>.body    State/outbox.corrupt.json
/// State/local.json             State/preferences.json
/// ```
public struct StorageLocation: Sendable, Hashable {
    public static var appGroup: String { LineupIdentity.appGroup }

    public let root: URL
    /// The App Group whose container `root` is; `nil` for any other folder.
    public let group: String?

    public init(root: URL, group: String? = nil) {
        self.root = root
        self.group = group
    }

    /// The App Group container, or nil when the entitlement is missing (a unit test host).
    public static func shared(group: String = appGroup) -> StorageLocation? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
            .map { StorageLocation(root: $0, group: group) }
    }

    /// A fresh folder under the temporary directory, for tests and previews.
    public static func temporary() -> StorageLocation {
        StorageLocation(root: FileManager.default.temporaryDirectory.appending(path: "lineup-\(UUID().uuidString)"))
    }

    public var cache: URL { root.appending(path: "Cache", directoryHint: .isDirectory) }
    public var snapshots: URL { cache.appending(path: "snapshots", directoryHint: .isDirectory) }
    public var images: URL { cache.appending(path: "images", directoryHint: .isDirectory) }
    public var state: URL { root.appending(path: "State", directoryHint: .isDirectory) }
    public var outbox: URL { state.appending(path: "outbox.json") }
    /// Bodies too large to sit in `outbox.json` (a meal photo), one `<entry id>.body` each.
    public var outboxBodies: URL { state.appending(path: "outbox", directoryHint: .isDirectory) }
    /// Where an `outbox.json` that no longer parses is moved, instead of being overwritten.
    public var corruptOutbox: URL { state.appending(path: "outbox.corrupt.json") }
    public var localState: URL { state.appending(path: "local.json") }
    public var preferences: URL { state.appending(path: "preferences.json") }

    /// The Darwin notification name for writes to `file`. In the App Group container it starts
    /// with the group, so a sandboxed Mac app may use it; any other folder (mock mode, tests)
    /// gets a name of its own, so it never wakes the real app's stores.
    func notificationName(for file: URL) -> String {
        let prefix = group ?? "lineup.\(Self.fnv1a(root.standardizedFileURL.path))"
        return "\(prefix).changed.\(file.lastPathComponent)"
    }

    /// Stable across processes, unlike `Hasher`.
    private static func fnv1a(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}

/// A state file that exists but cannot be read now (protected before the first unlock, or an
/// I/O error): nothing is written over it, and the value read last stays in memory.
public enum SharedStateError: Error, Sendable, Hashable {
    case unreadable
}

/// The Darwin notification posted after every write to a shared state file, so the other
/// processes' stores re-read it while they run. A suspended process misses it: its next read
/// still notices the change through the file's stamp.
final class SharedFileObserver: @unchecked Sendable {
    private let name: String
    private let token = OSAllocatedUnfairLock<Int32?>(initialState: nil)

    init(name: String) {
        self.name = name
    }

    static func post(_ name: String) {
        notify_post(name)
    }

    /// Calls `handler` on a background queue each time any process posts for this file.
    func start(_ handler: @escaping @Sendable () -> Void) {
        token.withLock { token in
            guard token == nil else { return }
            var registered: Int32 = 0
            let status = notify_register_dispatch(name, &registered, DispatchQueue.global(qos: .utility)) { _ in handler() }
            if status == NOTIFY_STATUS_OK { token = registered }
        }
    }

    deinit {
        if let token = token.withLock({ $0 }) { notify_cancel(token) }
    }
}

/// Atomic writes with the protection class of ARCHITECTURE §5: readable once the device has
/// been unlocked after a restart, so the extensions and background refresh can use them.
enum StoredFile {
    static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
            try data.write(to: url, options: [.atomic])
        #endif
    }

    static func read(_ url: URL) -> Data? {
        try? Data(contentsOf: url)
    }

    static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    /// The last time the file was written or read through the cache, for LRU retention.
    static func lastUse(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    static func touch(_ url: URL, at date: Date) {
        try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    static func size(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    static func contents(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []
    }

    /// Every regular file under `folder`, with its size, for "Vider le cache" and the cache size.
    static func totalSize(of folder: URL) -> Int {
        guard let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        else { return 0 }
        var total = 0
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true { total += values?.fileSize ?? 0 }
        }
        return total
    }
}

/// A state file that several processes write: the app, and the widget and notification
/// extensions whose intents run without opening it (ARCHITECTURE §8). Each change is a
/// coordinated read-modify-write of what is on disk now, so one process never overwrites what
/// another one has just added; `stamp` tells a reader that the file moved under it.
struct SharedFile: Sendable {
    /// What identifies one version of the file: an atomic write replaces the inode.
    struct Stamp: Hashable, Sendable {
        var inode: Int
        var modified: Date
        var size: Int
    }

    let url: URL
    /// Posted after every write that changed the file (`StorageLocation.notificationName`).
    let notification: String

    init(url: URL, in location: StorageLocation) {
        self.url = url
        notification = location.notificationName(for: url)
    }

    var stamp: Stamp? { Self.stamp(of: url) }

    /// The file is there but `data`, what reading it gave, is `nil`: it cannot be read now.
    func isUnreadable(_ data: Data?) -> Bool {
        data == nil && FileManager.default.fileExists(atPath: url.path)
    }

    private static func stamp(of url: URL) -> Stamp? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return Stamp(
            inode: (attributes[.systemFileNumber] as? NSNumber)?.intValue ?? 0,
            modified: attributes[.modificationDate] as? Date ?? .distantPast,
            size: (attributes[.size] as? NSNumber)?.intValue ?? 0)
    }

    func read() -> Data? {
        var data: Data?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            data = StoredFile.read(url)
        }
        return coordinationError == nil ? data : StoredFile.read(url)
    }

    /// Reads the file as it is now, lets `change` compute the next contents, and writes them
    /// before any other process may read or write it. `nil` removes the file.
    ///
    /// Returns the stamp of what this change left on disk, taken before the coordination ends:
    /// a stamp read afterwards could already be another process's next write, which the caller
    /// would then take as seen.
    @discardableResult
    func update(_ change: (Data?) throws -> Data?) throws -> Stamp? {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var failure: (any Error)?
        var written: Stamp?
        var changed = false
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { url in
            do {
                defer { written = Self.stamp(of: url) }
                let old = StoredFile.read(url)
                let next = try change(old)
                if next == old { return }
                changed = true
                if let next {
                    try StoredFile.write(next, to: url)
                } else {
                    StoredFile.remove(url)
                }
            } catch {
                failure = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let failure { throw failure }
        if changed { SharedFileObserver.post(notification) }
        return written
    }
}
