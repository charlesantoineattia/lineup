import Foundation
import HubAPI
import HubCore
import Testing

@Test func aLocationReportIsRetriedUnlessTheHubRefusedItsBody() {
    #expect(LocationOutbox.Outcome(.offline) == .failed)
    #expect(LocationOutbox.Outcome(.timedOut) == .failed)
    #expect(LocationOutbox.Outcome(.unauthorized) == .failed)
    #expect(LocationOutbox.Outcome(.server(status: 503, code: "storage", detail: nil)) == .failed)
    #expect(LocationOutbox.Outcome(.disabled(detail: "off")) == .failed)
    #expect(LocationOutbox.Outcome(.invalid(field: "zone", detail: "unknown zone")) == .refused)
    #expect(LocationOutbox.Outcome(.badRequest(detail: "bad")) == .refused)
    // The hub answered 2xx; only its body did not decode.
    #expect(LocationOutbox.Outcome(.decoding(description: "x")) == .sent)
}
