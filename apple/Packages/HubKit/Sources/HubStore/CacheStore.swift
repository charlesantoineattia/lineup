import Foundation
import HubCore

/// A server answer read back from the cache.
public struct Snapshot<Value: Sendable>: Sendable {
    public var value: Value
    public var etag: String?
    /// When the body was last received (`200`).
    public var fetchedAt: Date
    /// When the server last confirmed it (`200` or `304`): what "il y a 2 min" shows.
    public var checkedAt: Date
}

extension Snapshot: Equatable where Value: Equatable {}

/// The file cache of server snapshots and images (ARCHITECTURE §5), and the only writer of
/// `Cache/`. A snapshot file is `{"etag", "fetched_at", "checked_at", "body"}` where `body` is
/// the answer exactly as the server sent it, so a later build reads fields this one ignores.
public actor CacheStore {
    public struct Limits: Sendable, Hashable {
        public var logWeeks = 8
        public var mealDays = 30
        public var openedDays = 30
        /// Images, transcripts and fiches together.
        public var openedBytes = 200 * 1024 * 1024

        public init() {}
    }

    public let location: StorageLocation
    public let limits: Limits
    private let timeZone: TimeZone

    public init(location: StorageLocation, limits: Limits = Limits(), timeZone: TimeZone = TimeZone(identifier: "Europe/Paris")!) {
        self.location = location
        self.limits = limits
        self.timeZone = timeZone
    }

    // MARK: Snapshots

    /// The cached value, or nil. A snapshot that no longer decodes (the API moved) is dropped,
    /// so the next refresh fetches it whole.
    public func read<Value: Decodable & Sendable>(_ key: CacheKey, as type: Value.Type, at now: Date = Date()) -> Snapshot<Value>? {
        let url = file(key)
        guard let data = StoredFile.read(url) else { return nil }
        do {
            let envelope = try HubJSON.decoder().decode(Envelope<Value>.self, from: data)
            StoredFile.touch(url, at: now)
            return Snapshot(
                value: envelope.body, etag: envelope.etag, fetchedAt: envelope.fetchedAt,
                checkedAt: envelope.checkedAt ?? envelope.fetchedAt)
        } catch {
            StoredFile.remove(url)
            return nil
        }
    }

    /// The ETag to send as `If-None-Match`.
    public func etag(_ key: CacheKey) -> String? {
        guard let data = StoredFile.read(file(key)) else { return nil }
        return (try? HubJSON.decoder().decode(Header.self, from: data))?.etag
    }

    /// Stores a `200` answer. `body` must be the raw JSON the server sent.
    public func write(_ key: CacheKey, body: Data, etag: String?, at date: Date = Date()) throws {
        guard (try? JSONSerialization.jsonObject(with: body, options: [.fragmentsAllowed])) != nil else {
            throw CacheError.notJSON
        }
        let header = Header(etag: etag, fetchedAt: date, checkedAt: date)
        try StoredFile.write(Self.envelope(header, body: body), to: file(key))
    }

    /// A `304`: the body stays, only "checked at" moves.
    public func markChecked(_ key: CacheKey, at date: Date = Date()) throws {
        let url = file(key)
        guard let data = StoredFile.read(url),
            var header = try? HubJSON.decoder().decode(Header.self, from: data),
            let body = Self.rawBody(of: data)
        else { return }
        header.checkedAt = date
        try StoredFile.write(Self.envelope(header, body: body), to: url)
    }

    public func remove(_ key: CacheKey) {
        StoredFile.remove(file(key))
    }

    /// "Vider le cache", and unpairing: every snapshot and image goes.
    public func removeAll() {
        StoredFile.remove(location.cache)
    }

    public func contains(_ key: CacheKey) -> Bool {
        FileManager.default.fileExists(atPath: file(key).path)
    }

    /// When the server last confirmed the snapshot, without decoding its body: "données de
    /// 14:32" and the 60-second rule of ARCHITECTURE §8.
    public func checkedAt(_ key: CacheKey) -> Date? {
        guard let data = StoredFile.read(file(key)), let header = try? HubJSON.decoder().decode(Header.self, from: data)
        else { return nil }
        return header.checkedAt ?? header.fetchedAt
    }

    /// Snapshots and images together, in bytes, for Réglages › Données.
    public func size() -> Int {
        StoredFile.totalSize(of: location.cache)
    }

    // MARK: Images

    /// `<sha256>.<ext>` as the server names them; anything else is refused.
    public static func isImageName(_ name: String) -> Bool {
        name.wholeMatch(of: /[0-9a-f]{64}\.(jpg|jpeg|png|webp|heic)/) != nil
    }

    public func image(_ name: String, at now: Date = Date()) -> Data? {
        guard Self.isImageName(name) else { return nil }
        let url = location.images.appending(path: name)
        guard let data = StoredFile.read(url) else { return nil }
        StoredFile.touch(url, at: now)
        return data
    }

    public func writeImage(_ name: String, data: Data) throws {
        guard Self.isImageName(name) else { throw CacheError.badImageName }
        try StoredFile.write(data, to: location.images.appending(path: name))
    }

    // MARK: Retention

    /// Applies ARCHITECTURE §5's retention: old weeks of logs and days of meals go, transcripts
    /// and fiches not opened for 30 days go, then the least recently used images, transcripts
    /// and fiches until they fit the size cap. Returns the file names removed.
    @discardableResult
    public func applyRetention(now: Date = Date()) -> [String] {
        let today = LocalDay(now, in: timeZone)
        var removed: [String] = []
        var opened: [(url: URL, used: Date, size: Int)] = []
        for url in StoredFile.contents(of: location.snapshots) where url.pathExtension == "json" {
            let name = url.deletingPathExtension().lastPathComponent
            let expired: Bool =
                switch RetentionClass(file: name) {
                case .logs(let start): start.adding(days: 7 * limits.logWeeks) <= today
                case .meals(let day): day.adding(days: limits.mealDays) <= today
                case .opened:
                    now.timeIntervalSince(StoredFile.lastUse(url)) > Double(limits.openedDays) * 86_400
                case .kept: false
                }
            if expired {
                StoredFile.remove(url)
                removed.append(name)
            } else if case .opened = RetentionClass(file: name) {
                opened.append((url, StoredFile.lastUse(url), StoredFile.size(url)))
            }
        }
        for url in StoredFile.contents(of: location.images) {
            opened.append((url, StoredFile.lastUse(url), StoredFile.size(url)))
        }
        var total = opened.reduce(0) { $0 + $1.size }
        for entry in opened.sorted(by: { $0.used < $1.used }) where total > limits.openedBytes {
            StoredFile.remove(entry.url)
            total -= entry.size
            removed.append(entry.url.lastPathComponent)
        }
        return removed
    }

    // MARK: Files

    private func file(_ key: CacheKey) -> URL {
        location.snapshots.appending(path: key.file + ".json")
    }

    struct Header: Codable {
        var etag: String?
        var fetchedAt: Date
        var checkedAt: Date?

        enum CodingKeys: String, CodingKey {
            case etag
            case fetchedAt = "fetched_at"
            case checkedAt = "checked_at"
        }
    }

    struct Envelope<Body: Decodable>: Decodable {
        var etag: String?
        var fetchedAt: Date
        var checkedAt: Date?
        var body: Body

        enum CodingKeys: String, CodingKey {
            case etag, body
            case fetchedAt = "fetched_at"
            case checkedAt = "checked_at"
        }
    }

    /// The header's keys, then the server's bytes untouched as `body`.
    static func envelope(_ header: Header, body: Data) throws -> Data {
        var head = try HubJSON.encoder().encode(header)
        guard head.last == UInt8(ascii: "}") else { throw CacheError.notJSON }
        head.removeLast()
        if head.count > 1 { head.append(UInt8(ascii: ",")) }
        return head + Data(#""body":"#.utf8) + body + Data("}".utf8)
    }

    /// The raw `body` of a file this store wrote: everything after `"body":` but the last brace.
    static func rawBody(of data: Data) -> Data? {
        guard let marker = data.range(of: Data(#""body":"#.utf8)), data.last == UInt8(ascii: "}") else { return nil }
        return data[marker.upperBound..<data.index(before: data.endIndex)]
    }
}

public enum CacheError: Error, Sendable, Hashable {
    case notJSON
    case badImageName
}
