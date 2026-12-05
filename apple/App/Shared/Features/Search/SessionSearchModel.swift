import Foundation
import HubAPI
import HubCore
import Observation

/// The one server-side group of Recherche (DESIGN §8): full-text search over the sessions, asked
/// 250 ms after the last key. Only this group waits; the local ones answer at once.
@Observable @MainActor
final class SessionSearchModel {
    enum State: Equatable {
        case idle
        case loading(query: String)
        case loaded(SessionSearch)
        case failed(query: String, APIError)
    }

    private(set) var state: State = .idle
    @ObservationIgnored private var task: Task<Void, Never>?
    /// 250 ms after the last key; the snapshots of the loading state hold it longer.
    @ObservationIgnored var debounce: Duration = .milliseconds(250)

    /// "Chercher aussi dans les automatisations" turns this on for the query it was asked for;
    /// another query turns it off again.
    private(set) var includesAutomations = false
    @ObservationIgnored private var lastKey: String?
    @ObservationIgnored private var lastQuery: String?

    func search(_ text: String, scope: Scope, client: any HubClientProtocol, includingAutomations: Bool? = nil) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let includingAutomations {
            includesAutomations = includingAutomations
        } else if query != lastQuery {
            includesAutomations = false
        }
        lastQuery = query
        let key = "\(query)|\(scope.rawValue)|\(includesAutomations)"
        guard key != lastKey else { return }
        lastKey = key
        task?.cancel()
        guard query.count >= 2, !query.hasPrefix(">"), !query.hasPrefix("#"), !PaletteEngine.readsCommand(query) else {
            state = .idle
            return
        }
        state = .loading(query: query)
        let filter = Routes.Sessions.Filter(kind: includesAutomations ? .all : .interactive)
        task = Task { [client, debounce] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            do throws(APIError) {
                var result = try await client.send(Routes.Sessions.search(query, filter: filter, limit: 20))
                if scope != .all {
                    // The server counts every space; the header says what the scope lists.
                    result.results = result.results.filter { scope.contains($0.session.space) }
                    result.totalSessions = result.results.count
                }
                guard !Task.isCancelled else { return }
                self.state = .loaded(result)
            } catch {
                guard !Task.isCancelled, error != .cancelled else { return }
                self.state = .failed(query: query, error)
            }
        }
    }

    func cancel() {
        task?.cancel()
        lastKey = nil
        state = .idle
    }

    /// Whether the search came back with nothing.
    var isSettledEmpty: Bool {
        if case .loaded(let result) = state { return result.results.isEmpty }
        return false
    }

    /// Waits until the search answered or failed (snapshots and tests).
    func settled() async {
        while case .loading = state {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}
