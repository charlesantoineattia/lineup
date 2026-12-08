import Foundation
import HubAPI
import HubCore

/// Guide images and meal photos (ARCHITECTURE §6): fetched once with the bearer token, kept
/// in the cache by their content-hash name, served from there afterwards. `AsyncImage` cannot
/// send the header, so `HubImage` asks this store.
public actor ImageStore {
    public enum Kind: Sendable, Hashable {
        case guide
        case mealPhoto
        /// A picture of the chat, `<sha256>.<ext>` (`ChatFile.imageCacheName`), read from
        /// `/chat/files/<sha256>`.
        case chatFile
    }

    private let cache: CacheStore
    private let client: any HubClientProtocol
    private var inFlight: [String: Task<Data, any Error>] = [:]

    public init(cache: CacheStore, client: any HubClientProtocol) {
        self.cache = cache
        self.client = client
    }

    /// `name` as the API holds it: `images/<sha256>.<ext>` for a guide, `<sha256>.jpg` for a meal.
    public func data(for name: String, kind: Kind) async throws -> Data {
        let file = name.hasPrefix("images/") ? String(name.dropFirst("images/".count)) : name
        guard CacheStore.isImageName(file) else { throw CacheError.badImageName }
        if let cached = await cache.image(file) { return cached }
        if let running = inFlight[file] { return try await running.value }
        let client = self.client
        let cache = self.cache
        let task = Task<Data, any Error> {
            let endpoint: Endpoint<Data> =
                switch kind {
                case .guide: Routes.Images.guide(file)
                case .mealPhoto: Routes.Images.mealPhoto(file)
                case .chatFile: Routes.Chat.file(String(file.prefix { $0 != "." }))
                }
            let data = try await client.send(endpoint)
            try await cache.writeImage(file, data: data)
            return data
        }
        inFlight[file] = task
        defer { inFlight[file] = nil }
        return try await task.value
    }

    /// The cached copy only, for a list that must not start downloads while scrolling fast.
    public func cached(_ name: String) async -> Data? {
        let file = name.hasPrefix("images/") ? String(name.dropFirst("images/".count)) : name
        return await cache.image(file)
    }

    /// Downloads what is not cached yet, a few at a time, so a guide opened once shows its
    /// pictures offline (DESIGN §10, "Offline scope"). Failures are left for the next time.
    /// Returns how many images are now on the device.
    @discardableResult
    public func prefetch(_ names: [String], kind: Kind, concurrency: Int = 3) async -> Int {
        let unique = Array(Set(names))
        return await withTaskGroup(of: Bool.self) { group in
            var started = 0
            var stored = 0
            for name in unique {
                if started >= concurrency, let done = await group.next() { stored += done ? 1 : 0 }
                group.addTask { (try? await self.data(for: name, kind: kind)) != nil }
                started += 1
            }
            for await done in group { stored += done ? 1 : 0 }
            return stored
        }
    }
}
