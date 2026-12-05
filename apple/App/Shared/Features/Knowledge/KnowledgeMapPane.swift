import HubCore
import HubDesign
import SwiftUI

/// Carte with what floats on it (DESIGN §7.12.5, §7.12.6): the "Couleur" legend
/// bottom-leading, the camera buttons bottom-trailing, the captions of the states, the camera
/// requests of the store, the keyboard, haptics, and the map as one adjustable VoiceOver
/// element (§7.12.13).
struct KnowledgeMapPane: View {
    let graph: KnowledgeGraph
    let camera: MapCamera
    /// The height the iPhone peek sheet covers, so the buttons stay above it.
    var bottomInset: CGFloat = 0
    var fullScreen: MapControls.FullScreen?
    /// `false` while the full-screen map covers this one: it leaves the camera requests and the
    /// haptics to that map.
    var isActive = true
    var open: (String) -> Void

    @Environment(KnowledgeStore.self) private var store
    @Environment(AppLock.self) private var appLock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: Int?
    @State private var spokenGroup: Int?

    var body: some View {
        let state = mapState
        ZStack {
            if graph.hasLayout {
                map(state)
            } else {
                MapCaption(KnowledgeCopy.key("knowledge.state.building"))
            }
            if state.matching.isEmpty {
                NoMatchView()
                    .background(.regularMaterial, in: .rect(cornerRadius: Radius.card))
                    .padding(Spacing.xxl)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .background(Color.hub.mapBackground)
        .overlay(alignment: .bottom) { if graph.hasLayout { floating } }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            camera.viewport = Viewport(width: max(size.width, 1), height: max(size.height, 1))
            placeIfNeeded()
        }
        .onChange(of: graph.graph.rev) { _, _ in camera.updateMapRadius(graph.mapRadius) }
        .onChange(of: store.cameraRequest) { _, request in perform(request) }
        .sensoryFeedback(.selection, trigger: store.selection) { _, new in isActive && new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: camera.landings)
    }

    private var mapState: MapState {
        MapState(
            matching: store.matching, selected: store.selection.flatMap(graph.index(of:)), hits: store.hitIndices,
            hovered: hovered, linkMode: store.linkMode, proLocked: appLock.isEnabled && appLock.isLocked)
    }

    private func map(_ state: MapState) -> some View {
        GraphMapView(
            graph: graph, camera: camera, state: state, colorMode: store.colorMode,
            focusedNeighbour: store.focusedNeighbour.flatMap(graph.index(of:)),
            morph: store.graphChangedAt.map { (from: store.previousPositions, start: $0) },
            select: { index in store.select(index.map { graph.nodes[$0].id }, moveCamera: false) },
            open: { index in open(graph.nodes[index].id) },
            flyTo: { index in store.select(graph.nodes[index].id) },
            overview: { store.overview() },
            hover: { hovered = $0 }
        ) { index in
            NoteActions(id: graph.nodes[index].id, includesOpen: true)
        }
        .focusable()
        .focusEffectDisabled()
        .modifier(MapKeys(camera: camera, graph: graph, open: open))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(KnowledgeCopy.key("knowledge.map.hint"))
        .accessibilityAdjustableAction { direction in adjust(direction) }
        .accessibilityAction(named: KnowledgeCopy.key("knowledge.action.open")) {
            if let id = store.focusedNeighbour ?? store.selection { open(id) }
        }
        .accessibilityAction(named: KnowledgeCopy.key("knowledge.map.overview")) { store.overview() }
        .accessibilityAction(named: KnowledgeCopy.key("knowledge.map.zoom_in")) { zoom(1.6) }
        .accessibilityAction(named: KnowledgeCopy.key("knowledge.map.zoom_out")) { zoom(1 / 1.6) }
        .accessibilityAction(named: KnowledgeCopy.key("knowledge.map.switch_to_list")) { store.viewMode = .list }
        .accessibilityActions {
            if let fullScreen {
                Button(fullScreen.title) { fullScreen.toggle() }
            }
        }
    }

    private var floating: some View {
        HStack(alignment: .bottom) {
            MapLegend(
                title: KnowledgeCopy.key("knowledge.color"), entries: legendEntries,
                mode: Binding { store.colorMode } set: { store.colorMode = $0 },
                modeTitle: KnowledgeCopy.colorModeWord)
            Spacer(minLength: Spacing.m)
            MapControls(
                labels: .init(
                    overview: KnowledgeCopy.key("knowledge.map.overview"),
                    zoomIn: KnowledgeCopy.key("knowledge.map.zoom_in"),
                    zoomOut: KnowledgeCopy.key("knowledge.map.zoom_out")),
                fullScreen: fullScreen,
                overview: { store.overview() }, zoomIn: { zoom(1.6) }, zoomOut: { zoom(1 / 1.6) })
        }
        .padding(.horizontal, Spacing.l)
        .padding(.bottom, Spacing.l + bottomInset)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: bottomInset)
    }

    private var legendEntries: [MapLegend.Entry] {
        let filter = store.filter
        switch store.colorMode {
        case .type:
            let counts = graph.categoryCounts(scope: filter.scope, showExpired: filter.showExpired)
            return KBCategory.allCases.map { category in
                MapLegend.Entry(
                    id: category.rawValue, word: KnowledgeCopy.categoryWord(category),
                    symbol: KnowledgeSymbols.category(category), color: Color.hub.kb(category), count: counts[category] ?? 0)
            }
        case .space:
            let visible = graph.nodes.filter { filter.showExpired || !$0.expired }
            return [Space.pro, .perso].map { space in
                MapLegend.Entry(
                    id: space.rawValue, word: KnowledgeCopy.spaceWord(space),
                    symbol: space == .pro ? "square.fill" : "circle.fill", color: Color.hub.map(space),
                    count: visible.filter { $0.space == space }.count)
            }
        }
    }

    // MARK: Camera

    private func placeIfNeeded() {
        guard !camera.isPlaced, graph.hasLayout, camera.viewport.width > 1 else { return }
        camera.place(on: MapScene.framingPoints(graph: graph, state: mapState), mapRadius: graph.mapRadius, reduceMotion: reduceMotion)
        if let request = store.cameraRequest { perform(request) }
    }

    private func perform(_ request: KnowledgeStore.CameraRequest?) {
        guard let request, isActive, camera.isPlaced else { return }
        var target: OrbitRig
        switch request.move {
        case .flyTo(let id):
            guard let index = graph.index(of: id) else { return }
            target = camera.rig.flying(to: graph.positions[index])
        case .frame(let ids):
            let points = ids.compactMap(graph.index(of:)).map { graph.positions[$0] }
            guard !points.isEmpty else { return }
            target = points.count == 1 ? camera.rig.flying(to: points[0]) : fitVisible(points)
        case .overview:
            target = fitVisible(MapScene.framingPoints(graph: graph, state: mapState))
        case .group(let id):
            guard let group = graph.group(id), !group.members.isEmpty else { return }
            target = fitVisible(group.members.map { graph.positions[$0] })
        }
        if bottomInset > 0 { target.pan(by: Vec2(0, -bottomInset / 2), in: camera.viewport) }
        camera.animate(to: target, reduceMotion: reduceMotion, lands: true)
    }

    /// Frames `points` in the part of the map the sheet leaves visible.
    private func fitVisible(_ points: [Vec3]) -> OrbitRig {
        var rig = camera.fitting(points)
        let height = camera.viewport.height
        let visible = max(height - bottomInset, height * 0.3)
        if visible < height {
            rig.distance *= height / visible
            rig.clamp()
        }
        return rig
    }

    private func zoom(_ factor: Double) {
        var target = camera.rig
        target.zoom(by: factor, toward: nil, in: camera.viewport)
        camera.animate(to: target, reduceMotion: reduceMotion, duration: 0.25)
    }

    // MARK: VoiceOver

    private var accessibilityLabel: String {
        var label = KnowledgeCopy.string(
            "knowledge.map.a11y \(KnowledgeCopy.notes(store.matching.count)) \(KnowledgeCopy.groups(graph.groups.count))")
        if let id = store.selection, let node = graph.node(id) {
            label += " " + KnowledgeCopy.string("knowledge.map.a11y.selected \(node.title)")
        }
        return label
    }

    private var accessibilityValue: String {
        if let id = store.focusedNeighbour, let node = graph.node(id), let selected = store.selection.flatMap(graph.index(of:)),
            let neighbour = graph.neighbours(of: selected).first(where: { graph.nodes[$0.index].id == id })
        {
            return KnowledgeCopy.string("knowledge.map.a11y.neighbour \(node.title) \(KnowledgeCopy.relation(neighbour.relation))")
        }
        if store.selection == nil, let spokenGroup, graph.groups.indices.contains(spokenGroup) {
            let group = graph.groups[spokenGroup]
            return KnowledgeCopy.groupAccessibility(group.cluster.label, count: group.members.count)
        }
        return ""
    }

    /// Up and down walk the selection's neighbours, or the groups when nothing is selected.
    private func adjust(_ direction: AccessibilityAdjustmentDirection) {
        let forward = direction == .increment
        if store.selection != nil {
            store.stepNeighbour(forward: forward)
            if let id = store.focusedNeighbour { store.cameraRequest = .init(move: .flyTo(id)) }
        } else if !graph.groups.isEmpty {
            let count = graph.groups.count
            let next = spokenGroup.map { ($0 + (forward ? 1 : -1) + count) % count } ?? (forward ? 0 : count - 1)
            spokenGroup = next
            store.flyToGroup(graph.groups[next].id)
        }
    }
}

/// The keys of DESIGN §7.12.6 while the map has focus: arrows orbit by 15°, ⇧ + arrows pan,
/// F flies to the selection, ] and [ walk its neighbours, Return opens the one reached.
private struct MapKeys: ViewModifier {
    let camera: MapCamera
    let graph: KnowledgeGraph
    let open: (String) -> Void

    @Environment(KnowledgeStore.self) private var store

    func body(content: Content) -> some View {
        content
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                let step = OrbitRig.keyStep
                let pan = 48.0
                let shift = press.modifiers.contains(.shift)
                switch press.key {
                case .leftArrow: shift ? camera.pan(by: Vec2(pan, 0)) : camera.orbit(yaw: -step, pitch: 0)
                case .rightArrow: shift ? camera.pan(by: Vec2(-pan, 0)) : camera.orbit(yaw: step, pitch: 0)
                case .upArrow: shift ? camera.pan(by: Vec2(0, pan)) : camera.orbit(yaw: 0, pitch: step)
                default: shift ? camera.pan(by: Vec2(0, -pan)) : camera.orbit(yaw: 0, pitch: -step)
                }
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "fF[]")) { press in
                switch press.characters {
                case "[": store.stepNeighbour(forward: false)
                case "]": store.stepNeighbour(forward: true)
                default:
                    guard let id = store.selection else { return .ignored }
                    store.cameraRequest = .init(move: .flyTo(id))
                }
                return .handled
            }
            .onKeyPress(.return) {
                if store.focusedNeighbour != nil {
                    store.openFocusedNeighbour()
                } else if let id = store.selection {
                    open(id)
                } else {
                    return .ignored
                }
                return .handled
            }
    }
}
