import Foundation
import Testing
@testable import HubCore

@Suite("Knowledge: groups by source")
struct KnowledgeSourceGroupsTests {
    let graph = KnowledgeGraph(Self.make())

    @Test("L’assistant and Connaissances lead, then the sources by size")
    func order() {
        let sources = graph.sourceGroups(KBFilter())
        #expect(sources.map(\.source) == [
            KBFolderKey(root: .assistant, project: ""),
            KBFolderKey(root: .knowledge, project: ""),
            KBFolderKey(root: .memoryRepos, project: "intelligent-home-agent"),
            KBFolderKey(root: .memoryRepos, project: "widgets"),
            KBFolderKey(root: .memory, project: ""),
            KBFolderKey(root: .memoryFolders, project: "notes"),
        ])
        #expect(sources.map(\.count) == [3, 4, 7, 5, 1, 1])
    }

    @Test("A source's groups count only its own fiches, largest first, the ungrouped last")
    func subGroups() throws {
        let sources = graph.sourceGroups(KBFilter())
        let repo = try #require(sources.first { $0.source.project == "intelligent-home-agent" })
        #expect(repo.subGroups.map(\.id) == ["mail", "work", "-"])
        #expect(repo.subGroups.map(\.count) == [4, 2, 1])
        #expect(repo.subGroups.first?.group?.cluster.label == "email · browser")
        #expect(repo.subGroups.allSatisfy { sub in sub.members.allSatisfy { graph.nodes[$0].project == "intelligent-home-agent" } })
        let assistant = try #require(sources.first)
        #expect(assistant.subGroups.map(\.id) == ["sport", "mail"])
        #expect(assistant.subGroups.map(\.count) == [2, 1])
        #expect(sources.allSatisfy { $0.subGroups.map(\.count).reduce(0, +) == $0.count })
    }

    @Test("The scope and the expired fiches are respected, the folder filter is not")
    func scope() throws {
        let pro = graph.sourceGroups(KBFilter(scope: .pro))
        #expect(pro.map(\.source.root) == [.knowledge, .memoryRepos, .memory, .memoryFolders])
        #expect(pro.allSatisfy { $0.members.allSatisfy { graph.nodes[$0].space == .pro } })
        let perso = graph.sourceGroups(KBFilter(scope: .perso))
        #expect(perso.map(\.source) == [KBFolderKey(root: .assistant, project: ""), KBFolderKey(root: .memoryRepos, project: "widgets")])
        let withExpired = graph.sourceGroups(KBFilter(showExpired: true))
        #expect(withExpired.first { $0.source.project == "notes" }?.count == 2)
        let oneFolder = graph.sourceGroups(KBFilter(folders: [KBFolderKey(root: .memoryRepos, project: "widgets")]))
        #expect(oneFolder.count == 6)
        let decisions = graph.sourceGroups(KBFilter(categories: [.decision]))
        #expect(decisions.map(\.count) == [1])
        #expect(graph.sourceGroups(KBFilter(topics: ["nothing"])).isEmpty)
    }

    @Test("The mode reads back from its raw value")
    func mode() {
        #expect(KBGroupsMode(rawValue: "bySource") == .bySource)
        #expect(KBGroupsMode.allCases == [.byTopic, .bySource])
    }

    static func make() -> KBGraph {
        let spec: [(root: KBRoot, project: String, space: Space, cluster: String?, count: Int)] = [
            (.knowledge, "knowledge", .pro, "mail", 3),
            (.knowledge, "knowledge", .pro, "work", 1),
            (.assistant, "assistant", .perso, "sport", 2),
            (.assistant, "assistant", .perso, "mail", 1),
            (.memory, "", .pro, "work", 1),
            (.memoryRepos, "intelligent-home-agent", .pro, "mail", 4),
            (.memoryRepos, "intelligent-home-agent", .pro, "work", 2),
            (.memoryRepos, "intelligent-home-agent", .pro, nil, 1),
            (.memoryRepos, "widgets", .perso, "sport", 5),
            (.memoryFolders, "notes", .pro, "work", 1),
        ]
        var nodes: [KBNode] = []
        for row in spec {
            for _ in 0..<row.count {
                let i = nodes.count
                nodes.append(node(i, root: row.root, project: row.project, space: row.space, cluster: row.cluster))
            }
        }
        var expired = node(nodes.count, root: .memoryFolders, project: "notes", space: .pro, cluster: "work")
        expired.expired = true
        nodes.append(expired)
        nodes[0].type = "decision"
        let clusters = [("mail", "email · browser"), ("work", "work · cra"), ("sport", "sport · wing")].map { id, label in
            KBCluster(id: id, label: label, topics: [], size: 0, centroid: KBPoint(x: 0, y: 0, z: 0), radius: 0.1, spaces: nil)
        }
        return KBGraph(
            rev: "sources", layout: KBLayout(method: "test", version: 1, status: .ready, computedAt: nil),
            nodes: nodes, links: [], similar: [], clusters: clusters,
            facets: KBFacets(types: [:], spaces: [:], folders: [], topics: []),
            counts: KBCounts(notes: nodes.count, links: 0, similar: 0, dangling: 0, skipped: 0))
    }

    static func node(_ i: Int, root: KBRoot, project: String, space: Space, cluster: String?) -> KBNode {
        KBNode(
            id: "n\(i)", title: "Fiche \(i)", type: "fact", space: space, trust: .user, root: root, folder: "",
            project: project, topics: ["t"], created: "2026-01-01", validUntil: nil, expired: false, chars: 100,
            rev: "r\(i)", degree: 0, weight: 0.5, cluster: cluster, pos: KBPoint(x: 0, y: 0, z: 0))
    }
}
