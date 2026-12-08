import Foundation
import Testing

@testable import HubCore

/// The chat's link check against the cases the web app is tested on too.
@Suite("Link check")
struct LinkCheckTests {
    struct Cases: Decodable {
        struct Link: Decodable {
            struct Expect: Decodable {
                var action: String
                var host: String?
                var reasons: [String]
            }

            var name: String
            var url: String
            var text: String?
            var read: String
            var known: [String]?
            var expect: Expect
        }

        struct UserHosts: Decodable {
            var text: String
            var hosts: [String]
        }

        var links: [Link]
        var userHosts: [UserHosts]
    }

    static let cases: Cases = {
        var root = URL(filePath: #filePath)
        for _ in 0..<6 { root.deleteLastPathComponent() }
        let file = root.appending(path: "web/lineup/src/features/chat/linkCheck.cases.json")
        do {
            return try JSONDecoder().decode(Cases.self, from: Data(contentsOf: file))
        } catch {
            fatalError("The shared link cases could not be read at \(file.path): \(error)")
        }
    }()

    @Test("Every shared case", arguments: cases.links.map(\.name))
    func sharedCase(_ name: String) throws {
        let link = try #require(Self.cases.links.first { $0.name == name })
        let read = ChatRead(rawValue: link.read) ?? .unknown
        let verdict = LinkCheck.check(link.url, text: link.text, read: read, known: Set(link.known ?? []))
        #expect(verdict.action.rawValue == link.expect.action, "\(name)")
        #expect(verdict.host == link.expect.host, "\(name)")
        #expect(verdict.reasons.map(\.rawValue) == link.expect.reasons, "\(name)")
    }

    @Test func theUsersOwnSites() {
        for sample in Self.cases.userHosts {
            #expect(LinkCheck.userHosts(in: sample.text) == sample.hosts, "\(sample.text)")
        }
    }

    @Test func everyReasonHasACase() {
        let covered = Set(Self.cases.links.flatMap(\.expect.reasons))
        #expect(covered == Set(LinkCheck.Reason.allCases.map(\.rawValue)))
    }
}
