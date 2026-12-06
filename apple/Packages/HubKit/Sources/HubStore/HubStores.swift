import Foundation
import HubAPI

/// Every store on one location, as the app, the widgets and the notification extension open them.
public struct HubStores: Sendable {
    public let location: StorageLocation
    public let cache: CacheStore
    public let outbox: Outbox
    public let preferences: PreferencesStore
    public let local: LocalState
    public let keychain: KeychainStore

    /// `flushesOutbox`: on in the app, off in the widget and notification extensions, which only
    /// queue (`Outbox.flushesHere`). The default tells them apart by their `.appex` bundle.
    public init(location: StorageLocation, keychain: KeychainStore, flushesOutbox: Bool = Outbox.flushesByDefault) {
        self.location = location
        cache = CacheStore(location: location)
        outbox = Outbox(location: location, flushesHere: flushesOutbox)
        preferences = PreferencesStore(location: location)
        local = LocalState(location: location)
        self.keychain = keychain
    }

    public var flushesOutbox: Bool { outbox.flushesHere }

    public func images(client: any HubClientProtocol) -> ImageStore {
        ImageStore(cache: cache, client: client)
    }

    /// The flushes at launch and on network return, for the paired app (ARCHITECTURE §5).
    public func relay(client: any HubClientProtocol) -> OutboxRelay {
        OutboxRelay(outbox: outbox, client: client)
    }

    /// At launch and from background refresh: the cache retention of ARCHITECTURE §5, the runs
    /// past their 6 hours and the outbox body files no entry names. Returns the cache files
    /// removed.
    @discardableResult
    public func maintain(now: Date = Date()) async -> [String] {
        let removed = await cache.applyRetention(now: now)
        try? await local.prune(at: now)
        await outbox.removeOrphanBodies(now: now)
        return removed
    }

    /// "Vider le cache" (DESIGN §9.3): snapshots and images go; pending writes, local progress
    /// and the pairing stay.
    public func clearCache() async {
        await cache.removeAll()
    }

    /// Unpairing (ARCHITECTURE §7): the token, the cache, the outbox and the local state go.
    /// Preferences stay: they describe the device, not the pairing.
    public func unpair() async throws {
        try keychain.clear()
        await cache.removeAll()
        try await outbox.removeAll()
        await local.removeAll()
    }
}
