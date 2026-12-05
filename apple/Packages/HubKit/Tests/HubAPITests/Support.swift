import Foundation
import HubCore
@testable import HubAPI

/// A transport that records what it is asked and answers from a script.
actor StubTransport: HubTransport {
    struct Reply {
        var status: Int
        var body: Data
        var headers: [String: String]

        init(status: Int = 200, json: String = "{}", headers: [String: String] = [:]) {
            self.status = status
            self.body = Data(json.utf8)
            self.headers = headers
        }
    }

    private(set) var requests: [URLRequest] = []
    private var replies: [Reply]
    private var failure: (any Error)?

    init(_ replies: [Reply] = [Reply()], failure: (any Error)? = nil) {
        self.replies = replies
        self.failure = failure
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        if let failure { throw failure }
        let reply = replies.count > 1 ? replies.removeFirst() : replies[0]
        let response = HTTPURLResponse(
            url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        return (reply.body, response)
    }

    var last: URLRequest? { requests.last }
}

actor Flag {
    private(set) var raised = 0
    func raise() { raised += 1 }
}

func makeClient(
    _ transport: StubTransport, token: String? = "hub_test", onUnauthorized: @escaping HubClient.UnauthorizedHandler = {}
) -> HubClient {
    HubClient(
        configuration: HubClient.Configuration(host: "hub.example.test", appVersion: "1.0 (1)")!,
        transport: transport, token: { token }, onUnauthorized: onUnauthorized)
}

func bodyObject(_ data: Data?) -> [String: Any] {
    guard let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return object
}

func query(_ endpoint: Endpoint<some Sendable>) -> [String: String] {
    Dictionary(endpoint.query.map { ($0.name, $0.value) }, uniquingKeysWith: { $1 })
}

// Literal days and times keep the request tests readable. An invalid literal is a typo in a test.
extension LocalDay: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = LocalDay(value)! }
}

extension LocalTime: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = LocalTime(value)! }
}

extension LocalMoment: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = LocalMoment(value)! }
}

/// A mock on the fixtures as written, no latency.
func fixedMock(
    _ scenario: MockOptions.Scenario = .standard, onUnauthorized: @escaping HubClient.UnauthorizedHandler = {}
) -> MockHubClient {
    var options = MockOptions.fixed
    options.scenario = scenario
    return MockHubClient(options: options, onUnauthorized: onUnauthorized)
}
