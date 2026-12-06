import Foundation

/// A rectangle on screen, in points.
public struct ScreenRect: Sendable, Hashable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public func intersects(_ other: ScreenRect, padding: Double = 0) -> Bool {
        x - padding < other.maxX && other.x - padding < maxX && y - padding < other.maxY && other.y - padding < maxY
    }
}

/// A label the map shows: a fiche title beside its node, or a group name at its centre.
public struct PlannedLabel: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case node(Int)
        case group(String)
    }

    public var kind: Kind
    public var text: String
    /// The group's size, shown after its name in monospaced digits.
    public var count: Int?
    public var frame: ScreenRect
    public var isSelected: Bool

    public var id: String {
        switch kind {
        case .node(let i): "n\(i)"
        case .group(let id): "g\(id)"
        }
    }
}

/// Chooses which labels show (DESIGN §7.12.5): three tiers by camera distance, priorities,
/// greedy placement with collision rejection, at most 40 on screen (20 at accessibility sizes).
public struct LabelPlanner: Sendable {
    public static let defaultCap = 40
    public static let maxTitleLength = 28
    public static let midTierFiches = 12
    /// Gap between a node and its label.
    public static let nodeGap = 6.0

    /// The size a label takes for its text (measured by the view, which knows the font).
    public typealias Measure = @Sendable (_ text: String, _ isGroup: Bool) -> Vec2

    public var cap: Int
    public var measure: Measure

    public init(cap: Int = LabelPlanner.defaultCap, measure: @escaping Measure) {
        self.cap = cap
        self.measure = measure
    }

    /// "Release train needs a revi…": one line, cut at 28 characters.
    public static func truncate(_ title: String) -> String {
        guard title.count > maxTitleLength else { return title }
        return String(title.prefix(maxTitleLength - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Space kept between a label and the map's sides.
    public static let edgeMargin = 8.0

    /// Right of the node; left of it when the right side would leave the map; under it, centred
    /// and kept inside the map, when neither side has room.
    public static func labelFrame(node: SceneNode, size: Vec2, viewportWidth: Double) -> ScreenRect {
        let y = node.point.y - size.y / 2
        let right = node.point.x + node.radius + nodeGap
        if right + size.x <= viewportWidth - edgeMargin {
            return ScreenRect(x: right, y: y, width: size.x, height: size.y)
        }
        let left = node.point.x - node.radius - nodeGap - size.x
        if left >= edgeMargin {
            return ScreenRect(x: left, y: y, width: size.x, height: size.y)
        }
        let centred = max(edgeMargin, min(node.point.x - size.x / 2, viewportWidth - edgeMargin - size.x))
        return ScreenRect(x: centred, y: node.point.y + node.radius + nodeGap, width: size.x, height: size.y)
    }

    /// Centred on the top edge of the group's halo, so the name covers the rim rather than the
    /// nodes in the middle; kept inside the map.
    public static func groupFrame(halo: SceneHalo, size: Vec2, viewport: Viewport) -> ScreenRect {
        let x = max(edgeMargin, min(halo.center.x - size.x / 2, viewport.width - edgeMargin - size.x))
        let y = max(edgeMargin, halo.center.y - halo.radius - size.y / 2)
        return ScreenRect(x: x, y: y, width: size.x, height: size.y)
    }

    /// `labels` planned on an earlier pose, moved to where `scene` draws their node or halo:
    /// the set is chosen at most 30 times a second while the camera moves, the places every frame.
    public static func follow(_ labels: [PlannedLabel], scene: MapScene) -> [PlannedLabel] {
        let viewport = scene.projection.viewport
        var nodes: [Int: SceneNode] = [:]
        var halos: [String: SceneHalo] = [:]
        let wanted = Set(labels.compactMap { if case .node(let i) = $0.kind { i } else { nil } })
        for node in scene.nodes where wanted.contains(node.index) { nodes[node.index] = node }
        for halo in scene.halos { halos[halo.groupID] = halo }
        return labels.compactMap { label in
            var moved = label
            let size = Vec2(label.frame.width, label.frame.height)
            switch label.kind {
            case .node(let index):
                guard let node = nodes[index] else { return nil }
                moved.frame = labelFrame(node: node, size: size, viewportWidth: viewport.width)
            case .group(let id):
                guard let halo = halos[id] else { return nil }
                moved.frame = groupFrame(halo: halo, size: size, viewport: viewport)
            }
            return moved
        }
    }

    public func plan(scene: MapScene, graph: KnowledgeGraph, state: MapState, tier: LabelTier) -> [PlannedLabel] {
        let viewport = scene.projection.viewport
        var candidates: [(label: PlannedLabel, priority: Double)] = []

        func nodeLabel(_ node: SceneNode, priority: Double) {
            let fiche = graph.nodes[node.index]
            if state.proLocked && fiche.space == .pro { return }
            let text = Self.truncate(fiche.title)
            let size = measure(text, false)
            let frame = Self.labelFrame(node: node, size: size, viewportWidth: viewport.width)
            candidates.append((PlannedLabel(kind: .node(node.index), text: text, count: nil, frame: frame, isSelected: node.emphasis == .selected), priority))
        }

        func groupLabel(_ halo: SceneHalo, priority: Double) {
            guard let group = graph.group(halo.groupID) else { return }
            let visible = group.members.filter { state.matching.contains($0) }.count
            guard visible > 0 else { return }
            let size = measure("\(group.cluster.label) \(visible)", true)
            let frame = Self.groupFrame(halo: halo, size: size, viewport: viewport)
            candidates.append((PlannedLabel(kind: .group(group.id), text: group.cluster.label, count: visible, frame: frame, isSelected: false), priority))
        }

        let centre = viewport.center
        let diagonal = (viewport.width * viewport.width + viewport.height * viewport.height).squareRoot()
        let searching = state.hits != nil

        for node in scene.nodes {
            switch node.emphasis {
            case .selected:
                nodeLabel(node, priority: 1_000)
            case .ghost:
                continue
            default:
                if state.hovered == node.index {
                    nodeLabel(node, priority: 900)
                } else if searching && node.emphasis == .lit {
                    nodeLabel(node, priority: 500 + graph.nodes[node.index].weight)
                } else if state.selected != nil && node.emphasis == .lit && tier != .far {
                    nodeLabel(node, priority: 400 + graph.nodes[node.index].weight)
                }
            }
        }

        switch tier {
        case .far:
            for halo in scene.halos { groupLabel(halo, priority: 300 + Double(graph.group(halo.groupID)?.members.count ?? 0) / 1_000) }
        case .mid:
            for halo in scene.halos { groupLabel(halo, priority: 300 + Double(graph.group(halo.groupID)?.members.count ?? 0) / 1_000) }
            if !searching {
                let heavy = scene.nodes.filter { $0.emphasis >= .normal && $0.emphasis != .selected }
                    .sorted { graph.nodes[$0.index].weight > graph.nodes[$1.index].weight }
                    .prefix(Self.midTierFiches)
                for node in heavy { nodeLabel(node, priority: 200 + graph.nodes[node.index].weight) }
            }
        case .near:
            if !searching {
                let focusDepth = scene.projection.focusDepth
                let nearby = scene.nodes.filter {
                    $0.emphasis >= .normal && $0.emphasis != .selected && $0.depth <= focusDepth * 1.6
                }
                for node in nearby {
                    let fromCentre = (node.point - centre).length / max(diagonal, 1)
                    nodeLabel(node, priority: 100 - fromCentre * 50)
                }
            }
        }

        candidates.sort { $0.priority > $1.priority }
        var placed: [PlannedLabel] = []
        var taken = Set<String>()
        var occupied: [ScreenRect] = []
        for candidate in candidates where placed.count < cap {
            let label = candidate.label
            guard taken.insert(label.id).inserted else { continue }
            let f = label.frame
            guard f.maxX > 0, f.x < viewport.width, f.maxY > 0, f.y < viewport.height else { continue }
            if !label.isSelected && occupied.contains(where: { $0.intersects(f, padding: 2) }) { continue }
            placed.append(label)
            occupied.append(f)
        }
        return placed
    }
}
