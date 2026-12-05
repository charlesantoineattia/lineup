import Foundation
import HubCore

public enum HTTPMethod: String, Codable, Sendable, Hashable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

/// The answer of a route that sends no body back (`204`, or a `202` whose body the app ignores).
public struct NoContent: Codable, Sendable, Hashable {
    public init() {}
}

/// One route of `docs/hub-api.md`, with the type its answer decodes to.
///
/// Values are built by `Routes`; a store only chooses the route and its arguments.
public struct Endpoint<Response: Sendable>: Sendable {
    public var method: HTTPMethod
    /// Relative to `/hub/v1`, starting with `/`, every segment already percent-encoded.
    public var path: String
    public var query: [QueryItem]
    public var body: Data?
    /// The `rev` of the item being changed, sent as `If-Match: "<rev>"`.
    public var ifMatch: String?
    /// Set on every creating `POST` (§1.3). The outbox keeps it, so a replay reuses it.
    public var idempotencyKey: String?
    public var requiresAuth: Bool
    public var timeout: Duration
    /// `Accept`; nil means `application/json`.
    public var accept: String?
    /// Set when the body did not encode: the client throws `.encoding` instead of sending an empty body.
    public var bodyEncodingFailure: String?
    let decode: @Sendable (Data) throws -> Response

    init(
        method: HTTPMethod, path: String, query: [QueryItem] = [], body: Data? = nil,
        ifMatch: String? = nil, idempotencyKey: String? = nil, requiresAuth: Bool = true,
        timeout: Duration = .seconds(20), accept: String? = nil,
        decode: @escaping @Sendable (Data) throws -> Response
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.body = body
        self.ifMatch = ifMatch
        self.idempotencyKey = idempotencyKey
        self.requiresAuth = requiresAuth
        self.timeout = timeout
        self.accept = accept
        self.decode = decode
    }

    /// Decodes an answer body the way the client does, for a caller that holds raw data
    /// (the cache, or an outbox entry replayed through `HubClientProtocol.perform`).
    public func decodeResponse(_ data: Data) throws -> Response {
        try decode(data)
    }

    /// What the outbox stores to send this request again later.
    public var descriptor: RequestDescriptor {
        RequestDescriptor(
            method: method, path: path, query: query, body: body, ifMatch: ifMatch,
            idempotencyKey: idempotencyKey, requiresAuth: requiresAuth,
            timeoutSeconds: Double(timeout.components.seconds), accept: accept,
            bodyEncodingFailure: bodyEncodingFailure)
    }

    public func ifMatch(_ rev: String?) -> Endpoint {
        var copy = self
        copy.ifMatch = rev
        return copy
    }

    public func idempotencyKey(_ key: String) -> Endpoint {
        var copy = self
        copy.idempotencyKey = key
        return copy
    }

    /// `GET /x` → `"GET /x"`, the key used for logs, tests and mock failure rules.
    public var routeDescription: String { "\(method.rawValue) \(path)" }
}

public struct QueryItem: Codable, Sendable, Hashable {
    public var name: String
    public var value: String

    public init(_ name: String, _ value: String) {
        self.name = name
        self.value = value
    }
}

/// A request in a form that can be written to disk and sent again: the outbox's entry body.
public struct RequestDescriptor: Codable, Sendable, Hashable {
    public var method: HTTPMethod
    public var path: String
    public var query: [QueryItem]
    public var body: Data?
    public var ifMatch: String?
    public var idempotencyKey: String?
    public var requiresAuth: Bool
    public var timeoutSeconds: Double
    public var accept: String?
    public var bodyEncodingFailure: String?

    public init(
        method: HTTPMethod, path: String, query: [QueryItem] = [], body: Data? = nil, ifMatch: String? = nil,
        idempotencyKey: String? = nil, requiresAuth: Bool = true, timeoutSeconds: Double = 20,
        accept: String? = nil, bodyEncodingFailure: String? = nil
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.body = body
        self.ifMatch = ifMatch
        self.idempotencyKey = idempotencyKey
        self.requiresAuth = requiresAuth
        self.timeoutSeconds = timeoutSeconds
        self.accept = accept
        self.bodyEncodingFailure = bodyEncodingFailure
    }
}

/// A raw answer, for replays and image downloads.
public struct RawResponse: Sendable, Hashable {
    public var status: Int
    public var body: Data
    public var etag: String?
    public var contentType: String?

    public init(status: Int, body: Data, etag: String? = nil, contentType: String? = nil) {
        self.status = status
        self.body = body
        self.etag = etag
        self.contentType = contentType
    }
}

/// The result of a conditional `GET` (§1.2).
///
/// `body` is the answer exactly as the server sent it: the cache stores it with the ETag, never a
/// re-encoded `value`, which would drop the fields and enum values this build does not know and
/// keep them dropped after an app update, because the ETag still matches and the server answers `304`.
public enum Fetched<Value: Sendable>: Sendable {
    case modified(Value, etag: String?, body: Data)
    case notModified

    public var value: Value? {
        if case .modified(let value, _, _) = self { return value }
        return nil
    }
}

extension Fetched: Equatable where Value: Equatable {}

// MARK: Building blocks used by `Routes`

extension Endpoint {
    static func get(
        _ path: String, query: [QueryItem] = [], timeout: Duration = .seconds(20)
    ) -> Endpoint where Response: Decodable {
        Endpoint(method: .get, path: path, query: query, timeout: timeout, decode: Self.jsonDecoder)
    }

    static func send(
        _ method: HTTPMethod, _ path: String, query: [QueryItem] = [], creating: Bool = false,
        requiresAuth: Bool = true, timeout: Duration = .seconds(20)
    ) -> Endpoint where Response: Decodable {
        Endpoint(
            method: method, path: path, query: query,
            idempotencyKey: creating ? UUID().uuidString.lowercased() : nil,
            requiresAuth: requiresAuth, timeout: timeout, decode: Self.jsonDecoder)
    }

    static func send(
        _ method: HTTPMethod, _ path: String, body: some Encodable, query: [QueryItem] = [],
        creating: Bool = false, requiresAuth: Bool = true, timeout: Duration = .seconds(20)
    ) -> Endpoint where Response: Decodable {
        var endpoint = send(
            method, path, query: query, creating: creating, requiresAuth: requiresAuth, timeout: timeout)
        do {
            endpoint.body = try HubJSON.encoder().encode(body)
        } catch {
            endpoint.bodyEncodingFailure = "\(method.rawValue) \(path): \(HubClient.describe(error))"
        }
        return endpoint
    }

    @Sendable static func jsonDecoder(_ data: Data) throws -> Response where Response: Decodable {
        if Response.self == NoContent.self, let empty = NoContent() as? Response {
            return empty
        }
        return try HubJSON.decoder().decode(Response.self, from: data)
    }
}

extension Endpoint where Response == Data {
    static func raw(_ path: String, timeout: Duration = .seconds(20)) -> Endpoint {
        Endpoint(method: .get, path: path, timeout: timeout, accept: "image/*", decode: { $0 })
    }
}

/// Percent-encodes one path segment (an id may hold `.` or `-`, never `/`).
func segment(_ value: String) -> String {
    var allowed = CharacterSet.urlPathAllowed
    allowed.remove(charactersIn: "/?#")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
}
