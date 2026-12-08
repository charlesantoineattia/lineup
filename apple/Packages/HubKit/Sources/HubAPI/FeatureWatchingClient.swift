import Foundation
import HubCore

/// A client that tells, as the stores read their lists, which feature groups the hub serves: a
/// feature's root list answered is served, a `404 not_found` from the hub itself (with its error
/// envelope, never a bare proxy `404`) is not. The app hides what a hub does not serve.
public struct FeatureWatchingClient: HubClientProtocol {
    public let base: any HubClientProtocol
    private let report: @Sendable (HubFeature, Bool) async -> Void

    public init(_ base: any HubClientProtocol, report: @escaping @Sendable (HubFeature, _ served: Bool) async -> Void) {
        self.base = base
        self.report = report
    }

    public func fetch<Response: Sendable>(
        _ endpoint: Endpoint<Response>, ifNoneMatch etag: String?
    ) async throws(APIError) -> Fetched<Response> {
        let feature = endpoint.method == .get ? HubFeature(rootPath: endpoint.path) : nil
        do {
            let answer = try await base.fetch(endpoint, ifNoneMatch: etag)
            if let feature { await report(feature, true) }
            return answer
        } catch {
            if let feature, error == .notFound { await report(feature, false) }
            throw error
        }
    }

    public func perform(_ request: RequestDescriptor) async throws(APIError) -> RawResponse {
        try await base.perform(request)
    }

    public func lines(_ request: RequestDescriptor, lastEventID: String?) async throws(APIError) -> AsyncThrowingStream<String, any Error> {
        try await base.lines(request, lastEventID: lastEventID)
    }
}
