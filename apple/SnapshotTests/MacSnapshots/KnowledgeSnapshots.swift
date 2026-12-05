import HubAPI
import HubCore
import HubDesign
import HubDesignGallery
import SwiftUI
import XCTest

@testable import Lineup

/// Savoir on the Mac (DESIGN §7.12.3): the Liste column, Carte and the fiche inspector. The fixtures are moved to now, so the kb source reads as
/// refreshed a few minutes ago; `savoir-stale` keeps the fixed clock and shows the banner.
@MainActor
final class KnowledgeSnapshots: XCTestCase {
    func testSavoir() async throws {
        let model = AppModel.preview(Self.now)
        await model.knowledge.refresh()
        try snapshotSavoir(named: "savoir", model: model)
    }

    func testSavoirWithFiche() async throws {
        let model = AppModel.preview(Self.now)
        await model.knowledge.refresh()
        model.knowledge.select("acme-deploy-window")
        await model.knowledge.load(note: "acme-deploy-window")
        try snapshotSavoir(named: "savoir-fiche", model: model)
    }

    func testSavoirSearch() async throws {
        let model = AppModel.preview(Self.now)
        await model.knowledge.refresh()
        model.knowledge.searchText = "deploy"
        try await Task.sleep(for: .milliseconds(600))
        try snapshotSavoir(named: "savoir-search", model: model)
    }

    func testSavoirStale() async throws {
        let model = AppModel.preview()
        await model.knowledge.refresh()
        try snapshotSavoir(named: "savoir-stale", model: model)
    }

    /// The fiche on its own at the inspector's width. Inside the window the inspector is a glass
    /// pane, whose text the off-screen capture draws without the backdrop it adapts to.
    func testFichePane() async throws {
        let model = AppModel.preview(Self.now)
        await model.knowledge.refresh()
        model.knowledge.select("acme-deploy-window")
        await model.knowledge.load(note: "acme-deploy-window")
        let view = ScrollView {
            NoteDetailView(id: "acme-deploy-window")
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.l)
        }
        .background(Color.hubGroupedBackground)
        .lineupEnvironment(model)
        for scheme in [ColorScheme.light, .dark] {
            let data = try XCTUnwrap(MacSnapshot.png(of: view, size: CGSize(width: 400, height: 800), colorScheme: scheme))
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = "fiche-pane-mac-\(scheme == .dark ? "dark" : "light").png"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    /// "Groupes · Par source" at the inspector's width, on a store kept off the user defaults.
    func testGroupsBySourcePane() async throws {
        let model = AppModel.preview(Self.now)
        let store = KnowledgeStore(repository: model.repository, defaults: nil)
        await store.refresh()
        store.groupsMode = .bySource
        let graph = try XCTUnwrap(store.graph)
        let view = List { KnowledgeGroupsPanel(graph: graph, showsSummary: true) }
            .environment(store)
            .lineupEnvironment(model)
        for scheme in [ColorScheme.light, .dark] {
            let data = try XCTUnwrap(MacSnapshot.png(of: view, size: CGSize(width: 400, height: 800), colorScheme: scheme))
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = "groups-by-source-mac-\(scheme == .dark ? "dark" : "light").png"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    private static let now = MockOptions(clock: .live)

    private func snapshotSavoir(named name: String, model: AppModel) throws {
        // Not inside `PlaceholderShell`: its sidebar is a glass pane, which the off-screen capture
        // draws black. The real shell (A7) replaces it.
        let view = NavigationStack { RouteView(route: .knowledge(.home(space: nil))) }
            .lineupEnvironment(model)
        for scheme in [ColorScheme.light, .dark] {
            let data = try XCTUnwrap(MacSnapshot.png(of: view, colorScheme: scheme), name)
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = "\(name)-mac-\(scheme == .dark ? "dark" : "light").png"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

/// "Par source": the choice stays on the device, a source and a group narrow the map to it.
@MainActor
final class KnowledgeGroupsModeTests: XCTestCase {
    func testGroupsModeIsRememberedPerDevice() throws {
        let suite = "knowledge-groups-mode-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel.preview()
        let first = KnowledgeStore(repository: model.repository, defaults: defaults)
        XCTAssertEqual(first.groupsMode, .byTopic)
        first.groupsMode = .bySource
        XCTAssertEqual(KnowledgeStore(repository: model.repository, defaults: defaults).groupsMode, .bySource)
    }

    func testSourceAndSubGroupNarrowTheMap() async throws {
        let model = AppModel.preview()
        let store = KnowledgeStore(repository: model.repository, defaults: nil)
        await store.refresh()
        let graph = try XCTUnwrap(store.graph)
        let source = try XCTUnwrap(graph.sourceGroups(store.filter).first)
        store.focusSource(source)
        XCTAssertEqual(store.filter.folders, [source.source])
        XCTAssertEqual(graph.sourceGroups(store.filter).count, graph.sourceGroups(KBFilter()).count)
        store.focusSource(source)
        XCTAssertTrue(store.filter.folders.isEmpty)
        XCTAssertEqual(store.cameraRequest?.move, .overview)
        let subGroup = try XCTUnwrap(source.subGroups.first)
        store.focusSubGroup(subGroup, in: source)
        XCTAssertEqual(store.filter.folders, [source.source])
        XCTAssertEqual(store.cameraRequest?.move, .frame(subGroup.members.map { graph.nodes[$0].id }))
    }
}
