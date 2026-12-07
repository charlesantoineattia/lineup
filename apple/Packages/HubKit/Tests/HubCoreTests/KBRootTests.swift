import Foundation
import Testing

@testable import HubCore

/// A hub that names the assistant's notes root after the assistant (`GET /about`
/// `assistant_name`) still files those notes under the assistant.
struct KBRootTests {
    func root(_ raw: String) throws -> KBRoot {
        try JSONDecoder().decode([KBRoot].self, from: Data(#"["\#(raw)"]"#.utf8))[0]
    }

    @Test("A root named after the assistant reads as .assistant, only while that name is known")
    func assistantNamedRoot() throws {
        defer { KBRoot.assistantName = nil }
        KBRoot.assistantName = nil
        #expect(try root("sam") == .unknown)
        #expect(try root("assistant") == .assistant)

        KBRoot.assistantName = "  Sam "
        #expect(KBRoot.assistantName == "sam")
        #expect(try root("sam") == .assistant)
        #expect(try root("SAM") == .assistant)
        #expect(try root("assistant") == .assistant)
        #expect(try root("memory-repos") == .memoryRepos)
        #expect(try root("jo") == .unknown)
        #expect(try JSONEncoder().encode([try root("sam")]) == Data(#"["assistant"]"#.utf8))

        KBRoot.assistantName = "Memory"
        #expect(try root("memory") == .memory, "a generic root keeps its meaning")
        KBRoot.assistantName = ""
        #expect(KBRoot.assistantName == nil)
    }
}
