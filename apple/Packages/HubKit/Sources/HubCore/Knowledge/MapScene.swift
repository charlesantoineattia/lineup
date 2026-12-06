import Foundation

/// How a node is drawn, from the selection, the filters and the search (DESIGN §7.12.5).
public enum KBNodeEmphasis: Int, Sendable, Hashable, Comparable {
    /// Does not match the filters or the search: 10%, no label, not tappable.
    case ghost
    /// Something else is selected: 30%.
    case dimmed
    case normal
    /// A neighbour of the selection, or a search hit: full strength.
    case lit
    case selected

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public var opacity: Double {
        switch self {
        case .ghost: 0.10
        case .dimmed: 0.30
        case .normal, .lit, .selected: 1
        }
    }
}

/// What the map shows, independent of the camera: which nodes match, what is selected or lit.
public struct MapState: Sendable, Hashable {
    public var matching: Set<Int>
    public var selected: Int?
    /// Search hits (local and server) while a search is active; `nil` when no search runs.
    public var hits: Set<Int>?
    public var hovered: Int?
    public var linkMode: KBLinkMode
    /// Pro nodes are drawn but unlabelled and not openable while the Pro space is locked.
    public var proLocked: Bool

    public init(
        matching: Set<Int>, selected: Int? = nil, hits: Set<Int>? = nil, hovered: Int? = nil,
        linkMode: KBLinkMode = .links, proLocked: Bool = false
    ) {
        self.matching = matching
        self.selected = selected
        self.hits = hits
        self.hovered = hovered
        self.linkMode = linkMode
        self.proLocked = proLocked
    }
}

/// One node ready to draw.
public struct SceneNode: Sendable, Hashable {
    public var index: Int
    public var point: Vec2
    public var radius: Double
    public var depth: Double
    public var fogTier: Int
    public var emphasis: KBNodeEmphasis
    public var isExpired: Bool

    /// Whether a tap may select it.
    public var isTappable: Bool { emphasis != .ghost }
}

public struct SceneEdge: Sendable, Hashable {
    public enum Kind: Sendable, Hashable { case link, similar }

    public var from: Vec2
    public var to: Vec2
    public var kind: Kind
    public var fogTier: Int
    /// 1 for the selection's own edges (drawn at 70% of full), else the dimming of its ends.
    public var strength: Double
    public var isSelectionEdge: Bool
}

public struct SceneHalo: Sendable, Hashable {
    public var groupID: String
    public var center: Vec2
    public var radius: Double
    public var fogTier: Int
}

/// The map projected for one camera pose: what the renderer draws, back to front, and what
/// picking and labels read. The `GraphRenderer` boundary of DESIGN §7.12.4: no drawing code here.
public struct MapScene: Sendable {
    public static let minNodeRadius = 4.0
    public static let maxNodeRadius = 22.0
    public static let hitSlop = 22.0

    public let projection: Projection
    /// Far to near.
    public let nodes: [SceneNode]
    public let edges: [SceneEdge]
    public let halos: [SceneHalo]
    private let slot: [Int: Int]

    /// World radius of a node: `0.012 × (1 + 1.6 × weight)`.
    public static func worldRadius(weight: Double) -> Double {
        0.012 * (1 + 1.6 * min(max(weight, 0), 1))
    }

    public init(
        graph: KnowledgeGraph, state: MapState, rig: OrbitRig, viewport: Viewport, fog: FogRamp,
        positions: [Vec3]? = nil
    ) {
        let projection = Projection(rig: rig, viewport: viewport)
        self.projection = projection
        let places = positions ?? graph.positions
        let focus = projection.focusDepth
        let neighbours: Set<Int> = state.selected.map { s in Set(graph.neighbours(of: s).map(\.index)) } ?? []

        var nodes: [SceneNode] = []
        nodes.reserveCapacity(graph.count)
        var projected = [Projected?](repeating: nil, count: graph.count)
        for i in 0..<graph.count where i < places.count {
            let p = projection.project(places[i])
            guard p.isInFront else { continue }
            projected[i] = p
            let radius = min(max(Self.worldRadius(weight: graph.nodes[i].weight) * p.scale, Self.minNodeRadius), Self.maxNodeRadius)
            guard projection.isVisible(p, radius: radius) else { continue }
            nodes.append(SceneNode(
                index: i, point: p.point, radius: radius, depth: p.depth,
                fogTier: fog.tier(depth: p.depth, focusDepth: focus),
                emphasis: Self.emphasis(of: i, state: state, neighbours: neighbours),
                isExpired: graph.nodes[i].expired
            ))
        }
        nodes.sort { $0.depth > $1.depth }
        self.nodes = nodes
        slot = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.index, $0) })

        func emphasis(_ i: Int) -> KBNodeEmphasis {
            Self.emphasis(of: i, state: state, neighbours: neighbours)
        }

        var edges: [SceneEdge] = []
        func add(_ a: Int, _ b: Int, kind: SceneEdge.Kind) {
            guard let pa = projected[a], let pb = projected[b] else { return }
            let ea = emphasis(a), eb = emphasis(b)
            let isSelection = state.selected != nil && (state.selected == a || state.selected == b)
            let strength = isSelection ? 0.7 : min(ea.opacity, eb.opacity)
            let tier = max(fog.tier(depth: pa.depth, focusDepth: focus), fog.tier(depth: pb.depth, focusDepth: focus))
            edges.append(SceneEdge(from: pa.point, to: pb.point, kind: kind, fogTier: tier, strength: strength, isSelectionEdge: isSelection))
        }
        for link in graph.graph.links where link.from < graph.count && link.to < graph.count {
            add(link.from, link.to, kind: .link)
        }
        for pair in graph.graph.similar where pair.a < graph.count && pair.b < graph.count {
            let touchesSelection = state.selected == pair.a || state.selected == pair.b
            let touchesHover = state.hovered == pair.a || state.hovered == pair.b
            if state.linkMode == .linksAndSimilar || touchesSelection || touchesHover {
                add(pair.a, pair.b, kind: .similar)
            }
        }
        self.edges = edges

        var halos: [SceneHalo] = []
        for group in graph.groups {
            let p = projection.project(Vec3(group.cluster.centroid))
            guard p.isInFront else { continue }
            let radius = group.cluster.radius * p.scale
            guard projection.isVisible(p, radius: radius) else { continue }
            halos.append(SceneHalo(groupID: group.id, center: p.point, radius: radius, fogTier: fog.tier(depth: p.depth, focusDepth: focus)))
        }
        self.halos = halos
    }

    static func emphasis(of i: Int, state: MapState, neighbours: Set<Int>) -> KBNodeEmphasis {
        if state.selected == i { return .selected }
        guard state.matching.contains(i) else { return .ghost }
        if let hits = state.hits {
            return hits.contains(i) ? .lit : .ghost
        }
        guard state.selected != nil else { return .normal }
        return neighbours.contains(i) ? .lit : .dimmed
    }

    public func sceneNode(for index: Int) -> SceneNode? {
        slot[index].map { nodes[$0] }
    }

    /// The node a tap at `point` selects: the nearest tappable one within 22 pt of its edge, so
    /// small nodes still have a 44 pt target; the front one wins a tie.
    public func pick(at point: Vec2, slop: Double = MapScene.hitSlop) -> Int? {
        var best: (index: Int, gap: Double, depth: Double)?
        for node in nodes where node.isTappable {
            let gap = max((node.point - point).length - node.radius, 0)
            guard gap <= slop else { continue }
            if let current = best {
                if gap < current.gap - 0.5 || (abs(gap - current.gap) <= 0.5 && node.depth < current.depth) {
                    best = (node.index, gap, node.depth)
                }
            } else {
                best = (node.index, gap, node.depth)
            }
        }
        return best?.index
    }

    /// The world points of what is not ghosted, for Vue d'ensemble.
    public static func framingPoints(graph: KnowledgeGraph, state: MapState) -> [Vec3] {
        let indices: [Int]
        if let hits = state.hits, !hits.isEmpty {
            indices = Array(hits)
        } else if !state.matching.isEmpty {
            indices = Array(state.matching)
        } else {
            indices = Array(graph.nodes.indices)
        }
        return indices.filter { $0 < graph.positions.count }.map { graph.positions[$0] }
    }
}
