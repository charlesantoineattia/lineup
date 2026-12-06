import Foundation
import HubAPI
import Network

/// Starts the outbox flushes that do not follow a request (ARCHITECTURE §5): one at launch,
/// and one each time the device finds a network path again. `Repository` starts the third
/// kind, after a successful request. The app owns one relay while it is paired.
public actor OutboxRelay {
    private let outbox: Outbox
    private let client: any HubClientProtocol
    private let paths: @Sendable () -> AsyncStream<Bool>
    private var watching: Task<Void, Never>?

    /// `paths` yields whether a path is usable, as `NetworkPaths.reachability()` does; tests
    /// pass their own.
    public init(
        outbox: Outbox, client: any HubClientProtocol,
        paths: @escaping @Sendable () -> AsyncStream<Bool> = { NetworkPaths.reachability() }
    ) {
        self.outbox = outbox
        self.client = client
        self.paths = paths
    }

    public var isRunning: Bool { watching != nil }

    /// Flushes now, then on every return of the network. Calling it again does nothing, and so
    /// does calling it in a process that does not flush (`Outbox.flushesHere`).
    ///
    /// The path stream keeps only its newest value and is not read while a flush runs, so an
    /// offline-then-online change during a flush arrives as a single `true`. A flush that
    /// stopped for want of a network therefore counts as the path going away.
    public func start() {
        guard watching == nil, outbox.flushesHere else { return }
        let outbox = outbox
        let client = client
        let paths = paths()
        watching = Task {
            await outbox.flushIfPending(using: client)
            var wasOnline = true
            for await online in paths {
                let stalled = await outbox.isStalledOnNetwork
                if online, !wasOnline || stalled { await outbox.flushIfPending(using: client) }
                wasOnline = online
            }
        }
    }

    /// Unpairing, a revoked pairing, or the app going away.
    public func stop() {
        watching?.cancel()
        watching = nil
    }

    /// Pull to refresh, ⌘R and "Réessayer" in Réglages › Données. A flush already running is
    /// waited for, and what is still pending after it is sent: the result is the last flush's,
    /// so the caller always gets its `sent`, `failed` and `stoppedBy`.
    @discardableResult
    public func flushNow() async -> Outbox.FlushResult {
        await outbox.drain(using: client)
    }
}

/// Whether the device has a usable network path, from `NWPathMonitor`.
public enum NetworkPaths {
    /// The current state first, then each change. The monitor stops when the stream ends.
    public static func reachability() -> AsyncStream<Bool> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                continuation.yield(path.status == .satisfied)
            }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "lineup.network-paths"))
        }
    }
}
