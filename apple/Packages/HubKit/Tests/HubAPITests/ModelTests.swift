import Foundation
import HubCore
import HubFixtures
import Testing

/// The models themselves are tested in HubCoreTests; these are the shapes only the mock leans on.
@Suite("Models the mock serves")
struct ModelTests {
    @Test("Graph positions and index pairs decode from arrays")
    func graphArrays() throws {
        let response = try Fixtures.decode(KBGraphResponse.self, from: "kb-graph")
        let graph = response.graph
        #expect(graph.nodes.count == graph.counts.notes)
        #expect(graph.nodes.allSatisfy { $0.pos != nil })
        #expect(graph.links.allSatisfy { $0.from < graph.nodes.count && $0.to < graph.nodes.count })
        #expect(graph.similar.allSatisfy { $0.score >= 0.55 })
        #expect(graph.layout.status == .ready)
        #expect(try Fixtures.decode(KBNoteDetail.self, from: "kb-note").links.missing == ["acme-old-runbook"])
    }

    @Test("Every image a fixture guide names is a fixture image")
    func images() throws {
        let guides = try ["guide-workout", "guide-recipe", "guide-steps"].map {
            try Fixtures.decode(GuideResponse.self, from: $0).guide
        }
        let names = guides.flatMap { guide in
            guide.sessions.flatMap { $0.circuits.flatMap { $0.exercises.compactMap(\.imageName) } }
                + guide.steps.compactMap(\.imageName)
        }
        #expect(!names.isEmpty)
        for name in names {
            #expect((try? Fixtures.image(name)) != nil, "missing \(name)")
        }
    }
}
