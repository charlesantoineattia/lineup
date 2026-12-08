import Foundation
import HubCore
import HubFixtures
import Testing
@testable import HubAPI

@Suite("HubClient")
struct HubClientTests {
    @Test("The base URL comes from the paired host")
    func configuration() throws {
        let https = try #require(HubClient.Configuration(host: "assistant.example.test"))
        #expect(https.baseURL.absoluteString == "https://assistant.example.test/hub/v1")
        let dev = try #require(HubClient.Configuration(host: "http://localhost:8000"))
        #expect(dev.baseURL.absoluteString == "http://localhost:8000/hub/v1")
        #expect(HubClient.Configuration(host: "") == nil)
        #expect(HubClient.Configuration(host: "ftp://x.test") == nil)
        #expect(HubClient.Configuration(host: "x.test:8443")?.baseURL.absoluteString == "https://x.test:8443/hub/v1")
        #expect(HubClient.Configuration(host: "x.test/")?.baseURL.absoluteString == "https://x.test/hub/v1")
    }

    @Test("A host from a pairing link cannot carry a path, a query, a fragment or user info")
    func configurationHardening() {
        for host in ["x.test/evil?", "x.test/evil", "x.test?a=1", "x.test#f", "user@x.test", "user:pw@x.test",
                     "https://x.test/hub", "https://x.test?next=y"] {
            #expect(HubClient.Configuration(host: host) == nil, "\(host)")
        }
        #expect(HubClient.Configuration(host: "http://127.0.0.1:8000") != nil)
        #expect(HubClient.Configuration(host: "http://x.test") != nil || !HubClient.Configuration.allowsPlainHTTP)
    }

    @Test("Plain HTTP for a home server: an address of a home network only, never a public one")
    func homeNetwork() throws {
        for host in ["192.168.1.20", "10.0.0.7", "172.16.0.1", "172.31.255.254", "169.254.3.4"] {
            #expect(HubClient.Configuration.isHomeNetwork(host), "\(host)")
            let home = try #require(HubClient.Configuration(host: "http://\(host)"))
            #expect(home.baseURL.absoluteString == "http://\(host)/hub/v1")
            #expect(!home.isEncrypted)
        }
        for host in ["8.8.8.8", "172.32.0.1", "172.15.0.1", "100.64.0.1", "192.169.0.1", "lineup.local", "x.test",
                     "[fd00::1]", "192.168.1"] {
            #expect(!HubClient.Configuration.isHomeNetwork(host), "\(host)")
        }
        if !HubClient.Configuration.allowsPlainHTTP {
            #expect(HubClient.Configuration(host: "http://8.8.8.8") == nil)
            #expect(HubClient.Configuration(host: "http://x.test") == nil)
        }
        #expect(HubClient.Configuration(host: "192.168.1.20")?.isEncrypted == true)
    }

    @Test("The host is a DNS name or an IP address, and a bare loopback host is a development server")
    func configurationHostShape() {
        for host in ["x.test;a", "x.test:", "x.test:/", "-x.test", "x..test", "x_y.test", "x.test:0", "x.test:99999",
                     "999.1.1.1", "[zz]", "https://x.test;a"] {
            #expect(HubClient.Configuration(host: host) == nil, "\(host)")
        }
        #expect(HubClient.Configuration(host: "Hub-Example.com")?.baseURL.absoluteString == "https://Hub-Example.com/hub/v1")
        #expect(HubClient.Configuration(host: "10.0.0.7:8443")?.baseURL.absoluteString == "https://10.0.0.7:8443/hub/v1")
        #expect(HubClient.Configuration(host: "localhost:8000")?.baseURL.absoluteString == "http://localhost:8000/hub/v1")
        #expect(HubClient.Configuration(host: "https://localhost:8000")?.baseURL.absoluteString == "https://localhost:8000/hub/v1")
        #expect(HubClient.Configuration(host: "http://[::1]:8000")?.baseURL.absoluteString == "http://[::1]:8000/hub/v1")
    }

    @Test("Image routes ask for an image")
    func imageAccept() async throws {
        let transport = StubTransport([.init(json: "jpeg bytes", headers: ["Content-Type": "image/jpeg"])])
        _ = try await makeClient(transport).send(Routes.Images.mealPhoto("a.jpg"))
        #expect(await transport.last?.value(forHTTPHeaderField: "Accept") == "image/*")
        #expect(Routes.Images.guide("images/b.jpg").descriptor.accept == "image/*")
    }

    @Test("A body that does not encode fails before anything is sent")
    func encodingFailure() async {
        let transport = StubTransport()
        let endpoint = Routes.Meals.correctEstimate("m", EstimateCorrection(proteinG: .nan, kcal: 300))
        #expect(endpoint.body == nil)
        #expect(endpoint.bodyEncodingFailure?.hasPrefix("PUT /meals/m/estimate") == true)
        await #expect {
            try await makeClient(transport).send(endpoint)
        } throws: { error in
            guard let error = error as? APIError, case .encoding = error else { return false }
            return error.disposition == .failed
        }
        #expect(await transport.requests.isEmpty)
    }

    @Test("A new meal without a photo sends an empty photo field; an edit leaves it out")
    func mealPhotoField() {
        let meal = MealIn(date: "2026-11-26", time: "12:40", moment: .lunch, text: "Soupe", photo: .keep)
        #expect(bodyObject(Routes.Meals.create(meal).body)["photo"] as? String == "")
        #expect(bodyObject(Routes.Meals.update("m", meal).body).keys.contains("photo") == false)
    }

    @Test("Every request carries the bearer token, JSON headers and the user agent")
    func headers() async throws {
        let transport = StubTransport([.init(json: #"{"pro_groups": ["work"], "timezone": "Europe/Paris"}"#)])
        let client = makeClient(transport)
        let settings = try await client.send(Routes.settings())
        #expect(settings.proGroups == ["work"])
        let request = try #require(await transport.last)
        #expect(request.url?.absoluteString == "https://hub.example.test/hub/v1/settings")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer hub_test")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Lineup/1.0 (1)")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == nil)
        #expect(request.timeoutInterval == 20)
    }

    @Test("Writes send their body, If-Match with quotes, and the idempotency key")
    func writeHeaders() async throws {
        let reminder = #"{"reminder": {"id": "r", "rev": "r1", "space": "perso", "state": "later", "title": "t", "on": "2026-11-27", "editable": true, "details": ""}}"#
        let transport = StubTransport([.init(json: reminder)])
        let client = makeClient(transport)
        _ = try await client.send(Routes.Reminders.update("r", ReminderForm(title: "t", on: "2026-11-27"), rev: "5d0c"))
        var request = try #require(await transport.last)
        #expect(request.httpMethod == "PUT")
        #expect(request.value(forHTTPHeaderField: "If-Match") == "\"5d0c\"")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(bodyObject(request.httpBody)["title"] as? String == "t")
        #expect(request.value(forHTTPHeaderField: "Idempotency-Key") == nil)

        _ = try await client.send(Routes.Reminders.create(ReminderForm(title: "t", on: "2026-11-27"), idempotencyKey: "k-1"))
        request = try #require(await transport.last)
        #expect(request.value(forHTTPHeaderField: "Idempotency-Key") == "k-1")
        #expect(request.value(forHTTPHeaderField: "If-Match") == nil)
    }

    @Test("Query values are strictly encoded")
    func queryEncoding() async throws {
        let transport = StubTransport([.init(json: #"{"q": "c++ & co", "hits": []}"#)])
        _ = try await makeClient(transport).send(Routes.Knowledge.search("c++ & co=1"))
        let url = try #require(await transport.last?.url?.absoluteString)
        #expect(url.contains("q=c%2B%2B%20%26%20co%3D1"))
    }

    @Test("A conditional GET sends If-None-Match and reads 304 as not modified")
    func conditional() async throws {
        let sent = #"{"pro_groups": [], "timezone": "Europe/Paris", "added_later": {"x": 1}}"#
        let transport = StubTransport([
            .init(json: sent, headers: ["ETag": "W/\"abc\""]),
            .init(status: 304, json: ""),
        ])
        let client = makeClient(transport)
        let first = try await client.fetch(Routes.settings(), ifNoneMatch: nil)
        guard case .modified(_, let etag, let body) = first else { Issue.record("expected a body"); return }
        #expect(etag == "W/\"abc\"")
        #expect(body == Data(sent.utf8), "the cache gets the bytes the server sent, unknown keys included")
        let second = try await client.fetch(Routes.settings(), ifNoneMatch: etag)
        #expect(second.value == nil)
        #expect(await transport.last?.value(forHTTPHeaderField: "If-None-Match") == "W/\"abc\"")
    }

    @Test("204 decodes as NoContent")
    func noContent() async throws {
        let transport = StubTransport([.init(status: 204, json: "")])
        let result = try await makeClient(transport).send(Routes.Reminders.delete("r"))
        #expect(result == NoContent())
    }

    @Test("Error envelopes map to APIError")
    func errors() async {
        let cases: [(Int, String, APIError)] = [
            (400, #"{"detail": "bad", "code": "bad_request"}"#, .badRequest(detail: "bad")),
            (403, #"{"detail": "no", "code": "forbidden"}"#, .forbidden),
            (404, #"{"detail": "no", "code": "not_found"}"#, .notFound),
            (409, #"{"detail": "x", "code": "runs_by_itself"}"#, .runsByItself),
            (409, #"{"detail": "x", "code": "host_unreachable"}"#, .hostUnreachable),
            (
                409, #"{"detail": "Not ready to merge: GitHub shows it waiting for changes from us.", "code": "host_refused"}"#,
                .hostRefused(detail: "Not ready to merge: GitHub shows it waiting for changes from us.")
            ),
            (409, #"{"detail": "Every file name tried for this note is taken.", "code": "name_taken"}"#, .nameTaken),
            (409, #"{"detail": "x", "code": "gap", "expected_from_line": 1082}"#, .gap(expectedFromLine: 1082)),
            (413, #"{"detail": "x", "code": "too_large"}"#, .tooLarge),
            (422, #"{"detail": "until is before on", "code": "invalid", "field": "until"}"#,
             .invalid(field: "until", detail: "until is before on")),
            (422, #"{"detail": "change it on a computer", "code": "invalid", "field": null}"#,
             .invalid(field: nil, detail: "change it on a computer")),
            (502, #"{"detail": "github", "code": "upstream"}"#, .upstream(detail: "github")),
            (503, #"{"detail": "apns", "code": "disabled"}"#, .disabled(detail: "apns")),
            (500, "Internal Server Error", .server(status: 500, code: nil, detail: nil)),
            (418, #"{"detail": "tea", "code": "teapot"}"#, .server(status: 418, code: "teapot", detail: "tea")),
            (422, #"{"detail": [{"loc": ["body", "on"], "msg": "field required"}], "code": "invalid", "field": "on"}"#,
             .invalid(field: "on", detail: "")),
            (422, #"{"detail": [{"loc": ["body", "on"], "msg": "field required"}]}"#,
             .server(status: 422, code: nil, detail: nil)),
            (412, #"{"detail": "x", "code": "changed_elsewhere", "field": 3}"#, .changedElsewhere(current: nil)),
        ]
        for (status, body, expected) in cases {
            let client = makeClient(StubTransport([.init(status: status, json: body)]))
            await #expect(throws: expected) { try await client.send(Routes.settings()) }
        }
    }

    @Test("429 reads Retry-After")
    func rateLimited() async {
        let client = makeClient(
            StubTransport([.init(status: 429, json: #"{"detail": "slow", "code": "rate_limited"}"#, headers: ["Retry-After": "42"])]))
        await #expect(throws: APIError.rateLimited(retryAfter: .seconds(42))) {
            try await client.send(Routes.Devices.pair(PairRequest(code: "c", name: "n", platform: .ios)))
        }
        let bare = makeClient(StubTransport([.init(status: 429, json: "Too Many Requests", headers: ["Retry-After": "7"])]))
        await #expect(throws: APIError.rateLimited(retryAfter: .seconds(7))) { try await bare.send(Routes.overview()) }
    }

    @Test("Retry-After in seconds or as an HTTP date")
    func retryAfterForms() {
        let now = Fixtures.now  // Thu, 26 Nov 2026 14:30:00 GMT
        #expect(APIError.parseRetryAfter("120", now: now) == .seconds(120))
        #expect(APIError.parseRetryAfter(" 5 ", now: now) == .seconds(5))
        #expect(APIError.parseRetryAfter("Thu, 26 Nov 2026 14:31:00 GMT", now: now) == .seconds(60))
        #expect(APIError.parseRetryAfter("Thu, 26 Nov 2026 14:00:00 GMT", now: now) == .seconds(0))
        #expect(APIError.parseRetryAfter("-3", now: now) == .seconds(0))
        #expect(APIError.parseRetryAfter("soon", now: now) == nil)
        #expect(APIError.parseRetryAfter(nil, now: now) == nil)
    }

    @Test("Answers from the reverse proxy are server errors the outbox retries, not hub errors")
    func proxyAnswers() async {
        let cases: [(Int, String, [String: String])] = [
            (404, "404 page not found", ["Content-Type": "text/plain; charset=utf-8"]),
            (502, "Bad Gateway", ["Content-Type": "text/plain"]),
            (503, "no available server", ["Content-Type": "text/plain"]),
            (504, "Gateway Timeout", [:]),
            (404, #"{"detail": "Not Found"}"#, ["Content-Type": "application/json"]),
            (500, "", [:]),
        ]
        for (status, body, headers) in cases {
            let client = makeClient(StubTransport([.init(status: status, json: body, headers: headers)]))
            let expected = APIError.server(status: status, code: nil, detail: nil)
            await #expect(throws: expected, "\(status) \(body)") {
                try await client.send(Routes.Reminders.done("2026-11-26-call-the-accountant"))
            }
            #expect(expected.disposition == .retryLater, "\(status)")
        }
    }

    @Test("A bare 401 is not a revoked pairing; only the hub's unauthorized envelope is")
    func bareUnauthorized() async {
        let flag = Flag()
        let client = makeClient(StubTransport([.init(status: 401, json: "401 Unauthorized")]), onUnauthorized: { await flag.raise() })
        await #expect(throws: APIError.server(status: 401, code: nil, detail: nil)) { try await client.send(Routes.overview()) }
        #expect(await flag.raised == 0)
        #expect(APIError.server(status: 401, code: nil, detail: nil).disposition == .failed)
    }

    @Test("What the outbox does with every error, which ones queue a first write, which mean no way to the server")
    func dispositions() {
        let cases: [(APIError, APIError.Disposition, queues: Bool, connectivity: Bool)] = [
            (.badRequest(detail: ""), .failed, false, false),
            (.unauthorized, .stop, false, false),
            (.forbidden, .failed, false, false),
            (.notFound, .failed, false, false),
            (.runsByItself, .failed, false, false),
            (.hostUnreachable, .failed, false, false),
            (.gap(expectedFromLine: 1), .failed, false, false),
            (.changedElsewhere(current: nil), .failed, false, false),
            (.tooLarge, .failed, false, false),
            (.invalid(field: nil, detail: ""), .failed, false, false),
            (.rateLimited(retryAfter: nil), .retryLater, false, false),
            (.upstream(detail: ""), .retryLater, false, false),
            (.disabled(detail: ""), .retryLater, false, false),
            (.server(status: 500, code: nil, detail: nil), .retryLater, true, false),
            (.server(status: 502, code: nil, detail: nil), .retryLater, true, false),
            (.server(status: 503, code: nil, detail: nil), .retryLater, true, false),
            (.server(status: 503, code: "maintenance", detail: nil), .retryLater, false, false),
            (.server(status: 404, code: nil, detail: nil), .retryLater, true, false),
            (.server(status: 404, code: "gone", detail: nil), .failed, false, false),
            (.server(status: 408, code: nil, detail: nil), .retryLater, true, false),
            (.server(status: 429, code: nil, detail: nil), .retryLater, true, false),
            (.server(status: 418, code: "teapot", detail: nil), .failed, false, false),
            (.server(status: 401, code: nil, detail: nil), .failed, false, false),
            (.server(status: 400, code: nil, detail: nil), .failed, false, false),
            (.offline, .retryLater, true, true),
            (.timedOut, .retryLater, true, true),
            (.notPaired, .stop, false, false),
            (.decoding(description: ""), .failed, false, false),
            (.encoding(description: ""), .failed, false, false),
            (.transport(description: ""), .retryLater, true, false),
            (.cancelled, .retryLater, false, false),
        ]
        for (error, disposition, queues, connectivity) in cases {
            #expect(error.disposition == disposition, "\(error)")
            #expect(error.queuesWrite == queues, "\(error)")
            #expect(error.isConnectivity == connectivity, "\(error)")
        }
    }

    @Test("412 keeps the current item, decodable as the screen's model")
    func changedElsewhere() async throws {
        let body = #"""
            {"detail": "changed", "code": "changed_elsewhere", "current": {"reminder": {"id": "r", "rev": "new",
             "space": "perso", "state": "later", "title": "Changé ailleurs", "on": "2026-11-27", "editable": true, "details": ""}}}
            """#
        let client = makeClient(StubTransport([.init(status: 412, json: body)]))
        do {
            _ = try await client.send(Routes.Reminders.update("r", ReminderForm(title: "t", on: "d"), rev: "old"))
            Issue.record("expected a 412")
        } catch {
            let current = try #require(error.currentItem(as: ReminderResponse.self))
            #expect(current.reminder.title == "Changé ailleurs")
            #expect(current.reminder.rev == "new")
            #expect(error.code == "changed_elsewhere")
        }
    }

    @Test("401 tells the owner, so the pairing flips to revoked")
    func unauthorized() async {
        let flag = Flag()
        let client = makeClient(
            StubTransport([.init(status: 401, json: #"{"detail": "revoked", "code": "unauthorized"}"#)]),
            onUnauthorized: { await flag.raise() })
        await #expect(throws: APIError.unauthorized) { try await client.send(Routes.overview()) }
        #expect(await flag.raised == 1)
    }

    @Test("No token: notPaired, and nothing is sent")
    func notPaired() async {
        let transport = StubTransport()
        let client = makeClient(transport, token: nil)
        await #expect(throws: APIError.notPaired) { try await client.send(Routes.overview()) }
        #expect(await transport.requests.isEmpty)
    }

    @Test("Pairing works without a token")
    func pairWithoutToken() async throws {
        let body = #"""
            {"device": {"id": "d_1", "name": "iPhone", "kind": "app", "platform": "ios", "machine": null,
             "created_at": "2026-11-26T09:00:00Z", "push": {"registered": false}, "is_me": true}, "token": "hub_x"}
            """#
        let transport = StubTransport([.init(status: 201, json: body)])
        let response = try await makeClient(transport, token: nil).send(
            Routes.Devices.pair(PairRequest(code: "K7M4P9X2QF", name: "iPhone", platform: .ios)))
        #expect(response.token == "hub_x")
        #expect(await transport.last?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("Network failures map to offline, timedOut or transport")
    func network() async {
        let cases: [(URLError.Code, APIError)] = [
            (.notConnectedToInternet, .offline), (.networkConnectionLost, .offline), (.timedOut, .timedOut),
            (.cannotConnectToHost, .timedOut), (.cancelled, .cancelled),
        ]
        for (code, expected) in cases {
            let client = makeClient(StubTransport(failure: URLError(code)))
            await #expect(throws: expected) { try await client.send(Routes.overview()) }
        }
        let other = makeClient(StubTransport(failure: URLError(.badServerResponse)))
        await #expect(throws: APIError.transport(description: "URLError \(URLError.Code.badServerResponse.rawValue)")) {
            try await other.send(Routes.overview())
        }
    }

    @Test("An answer that does not decode names the route and the key, never the body")
    func decoding() async {
        let client = makeClient(StubTransport([.init(json: #"{"timezone": "secret text"}"#)]))
        do {
            _ = try await client.send(Routes.settings())
            Issue.record("expected a decoding error")
        } catch {
            guard case .decoding(let description) = error else { Issue.record("got \(error)"); return }
            #expect(description.contains("GET /settings"))
            #expect(description.contains("proGroups") || description.contains("pro_groups"))
            #expect(!description.contains("secret text"))
        }
    }

    @Test("The outbox replays a stored request as it was")
    func replay() async throws {
        let transport = StubTransport([.init(status: 201, json: #"{"ok": true}"#, headers: ["ETag": "W/\"1\""])])
        let client = makeClient(transport)
        let descriptor = Routes.Reminders.create(ReminderForm(title: "t", on: "d"), idempotencyKey: "k-7").descriptor
        let raw = try await client.perform(descriptor)
        #expect(raw.status == 201)
        #expect(raw.etag == "W/\"1\"")
        let request = try #require(await transport.last)
        #expect(request.value(forHTTPHeaderField: "Idempotency-Key") == "k-7")
        #expect(request.httpBody == descriptor.body)
    }
}
