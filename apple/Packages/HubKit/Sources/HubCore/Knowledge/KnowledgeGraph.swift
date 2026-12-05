import Foundation

/// A neighbour of a fiche on the graph, and how it relates.
public struct KBNeighbour: Sendable, Hashable {
    public enum Relation: Sendable, Hashable {
        /// This fiche cites the neighbour.
        case cites
        /// The neighbour cites this fiche.
        case citedBy
        /// Links in both directions.
        case both
        /// Similarity only, with its cosine.
        case similar(Double)
    }

    public var index: Int
    public var relation: Relation

    public var isLink: Bool {
        if case .similar = relation { return false }
        return true
    }

    public var score: Double? {
        if case .similar(let score) = relation { return score }
        return nil
    }
}

/// How close a proche is, in words (DESIGN §7.12.7).
public enum KBCloseness: Sendable, Hashable {
    case veryClose, close, near

    public init(score: Double) {
        if score >= 0.75 {
            self = .veryClose
        } else if score >= 0.65 {
            self = .close
        } else {
            self = .near
        }
    }
}

/// One group of the map with what Liste and "Groupes" show about it.
public struct KBGroupSummary: Sendable, Hashable, Identifiable {
    public var id: String { cluster.id }
    public var cluster: KBCluster
    public var members: [Int]
    public var topTopics: [String]
}

/// One source of "Groupes · Par source": a folder of the Dossier filter, its fiches, and the
/// groups they fall in with how many of the source's fiches each holds.
public struct KBSourceGroups: Sendable, Hashable, Identifiable {
    public struct SubGroup: Sendable, Hashable, Identifiable {
        /// `nil` for the source's fiches in no group.
        public var group: KBGroupSummary?
        /// The source's fiches in this group only.
        public var members: [Int]

        public var id: String { group?.id ?? "-" }
        public var count: Int { members.count }
    }

    public var source: KBFolderKey
    public var members: [Int]
    public var subGroups: [SubGroup]

    public var id: String { "\(source.root.rawValue)/\(source.project)" }
    public var count: Int { members.count }
}

/// The orders of Liste (DESIGN §7.12.8).
public enum KBSort: String, Codable, Sendable, Hashable, CaseIterable {
    case byGroup, byFolder, byType, mostLinked, newest
}

/// A section of Liste: a key (group id, folder, type) and the fiches in it, in order.
public struct KBListSection: Sendable, Hashable, Identifiable {
    public enum Key: Sendable, Hashable {
        case group(KBCluster)
        case ungrouped
        case folder(KBFolderKey)
        case category(KBCategory)
        case all
    }

    public var key: Key
    public var nodes: [Int]

    public var id: String {
        switch key {
        case .group(let cluster): "g:\(cluster.id)"
        case .ungrouped: "g:-"
        case .folder(let folder): "f:\(folder.root.rawValue)/\(folder.project)"
        case .category(let category): "t:\(category.rawValue)"
        case .all: "all"
        }
    }
}

/// The graph of `GET /kb/graph` with the lookups every screen of Savoir needs, built once per
/// graph revision: ids, positions, neighbours, groups, facets.
public struct KnowledgeGraph: Sendable {
    public let graph: KBGraph
    public let nodes: [KBNode]
    public let positions: [Vec3]
    /// False while the server's layout is building (`pos` is null): Liste works, the map waits.
    public let hasLayout: Bool
    public let mapRadius: Double
    private let indexByID: [String: Int]
    public let outLinks: [[Int]]
    public let inLinks: [[Int]]
    /// Best first.
    public let similar: [[(index: Int, score: Double)]]
    public let groups: [KBGroupSummary]
    private let groupIndex: [String: Int]

    public init(_ graph: KBGraph) {
        self.graph = graph
        nodes = graph.nodes
        let count = graph.nodes.count
        hasLayout = count > 0 && graph.layout.status != .building && graph.nodes.allSatisfy { $0.pos != nil }
        positions = graph.nodes.map { $0.pos.map(Vec3.init) ?? .zero }
        var ids: [String: Int] = [:]
        for (i, node) in graph.nodes.enumerated() where ids[node.id] == nil { ids[node.id] = i }
        indexByID = ids

        var out = Array(repeating: [Int](), count: count)
        var incoming = Array(repeating: [Int](), count: count)
        for link in graph.links where link.from < count && link.to < count && link.from >= 0 && link.to >= 0 {
            out[link.from].append(link.to)
            incoming[link.to].append(link.from)
        }
        outLinks = out
        inLinks = incoming
        var near = Array(repeating: [(index: Int, score: Double)](), count: count)
        for pair in graph.similar where pair.a < count && pair.b < count && pair.a >= 0 && pair.b >= 0 {
            near[pair.a].append((pair.b, pair.score))
            near[pair.b].append((pair.a, pair.score))
        }
        similar = near.map { $0.sorted { $0.score > $1.score } }

        let radii = positions.map(\.length).sorted()
        mapRadius = radii.isEmpty ? 1 : max(radii[min(radii.count - 1, Int(Double(radii.count) * 0.95))], 0.2)

        var members: [String: [Int]] = [:]
        for (i, node) in graph.nodes.enumerated() {
            if let cluster = node.cluster { members[cluster, default: []].append(i) }
        }
        var summaries: [KBGroupSummary] = []
        var lookup: [String: Int] = [:]
        for cluster in graph.clusters {
            let list = members[cluster.id] ?? []
            guard !list.isEmpty else { continue }
            var topicCounts: [String: Int] = [:]
            for i in list {
                for topic in graph.nodes[i].topics { topicCounts[topic, default: 0] += 1 }
            }
            let ordered = cluster.topics + topicCounts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
            var seen = Set<String>()
            let top = ordered.filter { seen.insert($0).inserted }.prefix(3)
            lookup[cluster.id] = summaries.count
            summaries.append(KBGroupSummary(cluster: cluster, members: list, topTopics: Array(top)))
        }
        groups = summaries.sorted { $0.members.count > $1.members.count }
        groupIndex = Dictionary(uniqueKeysWithValues: groups.enumerated().map { ($1.id, $0) })
    }

    public var count: Int { nodes.count }
    public var isEmpty: Bool { nodes.isEmpty }

    public func index(of id: String) -> Int? { indexByID[id] }

    public func node(_ id: String) -> KBNode? { indexByID[id].map { nodes[$0] } }

    public func group(_ id: String?) -> KBGroupSummary? {
        guard let id, let index = groupIndex[id] else { return nil }
        return groups[index]
    }

    public func linkCount(_ i: Int) -> Int { Set(outLinks[i] + inLinks[i]).count }

    /// Links first (cited, then citing), then proches by score: the order of `]` and `[`.
    public func neighbours(of i: Int) -> [KBNeighbour] {
        var result: [KBNeighbour] = []
        var seen = Set<Int>()
        let outs = Set(outLinks[i])
        let ins = Set(inLinks[i])
        for j in outLinks[i] + inLinks[i] where j != i && seen.insert(j).inserted {
            let relation: KBNeighbour.Relation = outs.contains(j) && ins.contains(j) ? .both : (outs.contains(j) ? .cites : .citedBy)
            result.append(KBNeighbour(index: j, relation: relation))
        }
        for pair in similar[i] where pair.index != i && seen.insert(pair.index).inserted {
            result.append(KBNeighbour(index: pair.index, relation: .similar(pair.score)))
        }
        return result
    }

    /// The ids to prefetch after a fiche opens: its links and proches, 8 at most.
    public func prefetchIDs(for id: String, limit: Int = 8) -> [String] {
        guard let i = index(of: id) else { return [] }
        return neighbours(of: i).prefix(limit).map { nodes[$0.index].id }
    }

    /// Indices matching the filter and the text.
    public func matching(_ filter: KBFilter, text: KBTextMatch = KBTextMatch("")) -> [Int] {
        nodes.indices.filter { filter.matches(nodes[$0]) && text.matches(nodes[$0]) }
    }

    /// Liste: the matching fiches in sections, in the chosen order.
    public func sections(_ indices: [Int], sort: KBSort) -> [KBListSection] {
        let byTitle: (Int, Int) -> Bool = { a, b in
            nodes[a].title.localizedStandardCompare(nodes[b].title) == .orderedAscending
        }
        switch sort {
        case .byGroup:
            var buckets: [String: [Int]] = [:]
            var loose: [Int] = []
            for i in indices {
                if let cluster = nodes[i].cluster, group(cluster) != nil {
                    buckets[cluster, default: []].append(i)
                } else {
                    loose.append(i)
                }
            }
            var sections = groups.compactMap { summary -> KBListSection? in
                guard let list = buckets[summary.id], !list.isEmpty else { return nil }
                return KBListSection(key: .group(summary.cluster), nodes: list.sorted { (nodes[$0].weight, nodes[$1].title) > (nodes[$1].weight, nodes[$0].title) })
            }
            if !loose.isEmpty { sections.append(KBListSection(key: .ungrouped, nodes: loose.sorted(by: byTitle))) }
            return sections
        case .byFolder:
            let buckets = Dictionary(grouping: indices) { KBFolderKey(nodes[$0]) }
            return buckets.keys.sorted().map { KBListSection(key: .folder($0), nodes: buckets[$0]!.sorted(by: byTitle)) }
        case .byType:
            let buckets = Dictionary(grouping: indices) { KBCategory(type: nodes[$0].type) }
            return KBCategory.allCases.compactMap { category in
                guard let list = buckets[category] else { return nil }
                return KBListSection(key: .category(category), nodes: list.sorted(by: byTitle))
            }
        case .mostLinked:
            let sorted = indices.sorted { (linkCount($0), nodes[$0].weight) > (linkCount($1), nodes[$1].weight) }
            return sorted.isEmpty ? [] : [KBListSection(key: .all, nodes: sorted)]
        case .newest:
            let sorted = indices.sorted { (nodes[$0].created ?? "", nodes[$1].title) > (nodes[$1].created ?? "", nodes[$0].title) }
            return sorted.isEmpty ? [] : [KBListSection(key: .all, nodes: sorted)]
        }
    }

    /// The Type chips with their counts, over the fiches of the scope.
    public func categoryCounts(scope: Scope, showExpired: Bool) -> [KBCategory: Int] {
        var counts: [KBCategory: Int] = [:]
        for node in nodes where scope.contains(node.space) && (showExpired || !node.expired) {
            counts[KBCategory(type: node.type), default: 0] += 1
        }
        return counts
    }

    /// The folders of the Dossier filter with their counts, in root order.
    public func folderCounts() -> [(folder: KBFolderKey, count: Int)] {
        let buckets = Dictionary(grouping: nodes.indices) { KBFolderKey(nodes[$0]) }
        return buckets.keys.sorted().map { ($0, buckets[$0]!.count) }
    }

    /// "Groupes · Par source": every source with fiches passing `filter`, the assistant and Connaissances
    /// first, then the largest. The folder filter is left out, so choosing a source never empties
    /// the others. Inside a source its groups go largest first, the ungrouped fiches last.
    public func sourceGroups(_ filter: KBFilter) -> [KBSourceGroups] {
        var open = filter
        open.folders = []
        let buckets = Dictionary(grouping: matching(open)) { KBFolderKey(nodes[$0]) }
        let sources = buckets.map { source, members -> KBSourceGroups in
            var byGroup: [String: [Int]] = [:]
            var loose: [Int] = []
            for i in members {
                if let id = nodes[i].cluster, group(id) != nil { byGroup[id, default: []].append(i) } else { loose.append(i) }
            }
            var subGroups = byGroup.map { id, list in KBSourceGroups.SubGroup(group: group(id), members: list) }
                .sorted { a, b in
                    a.count != b.count ? a.count > b.count : (groupIndex[a.id] ?? .max) < (groupIndex[b.id] ?? .max)
                }
            if !loose.isEmpty { subGroups.append(KBSourceGroups.SubGroup(group: nil, members: loose)) }
            return KBSourceGroups(source: source, members: members, subGroups: subGroups)
        }
        return sources.sorted { a, b in
            let (ra, rb) = (Self.sourceRank(a.source), Self.sourceRank(b.source))
            if ra != rb { return ra < rb }
            return a.count != b.count ? a.count > b.count : a.source < b.source
        }
    }

    private static func sourceRank(_ source: KBFolderKey) -> Int {
        switch source.root {
        case .assistant: 0
        case .knowledge: 1
        default: 2
        }
    }

    /// The 20 most used topics.
    public func topTopics(limit: Int = 20) -> [(topic: String, count: Int)] {
        var counts: [String: Int] = [:]
        for node in nodes {
            for topic in node.topics { counts[topic, default: 0] += 1 }
        }
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(limit).map { ($0.key, $0.value) }
    }

    /// Ids of the fiches new in `self` compared with `older`: the "3 nouvelles fiches" toast.
    public func newIDs(since older: KnowledgeGraph?) -> [String] {
        guard let older else { return [] }
        return nodes.map(\.id).filter { older.index(of: $0) == nil }
    }
}

extension NoteRef {
    /// The reference of a fiche in the graph, before its own answer arrives.
    public init(_ node: KBNode) {
        self.init(id: node.id, title: node.title, type: node.type, space: node.space, expired: node.expired)
    }
}
