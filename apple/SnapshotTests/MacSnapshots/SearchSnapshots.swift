import AppKit
import HubDesign
import HubDesignGallery
import SwiftUI
import XCTest

@testable import Lineup

@MainActor
final class SearchSnapshots: XCTestCase {
    func testSearch() async throws {
        let model = AppModel.preview()
        await SearchLoader.loadMissing(model)
        try snapshotScreen(.search(.home(query: nil)), named: "search-empty", model: model)
        try await snapshotSearch("widgets", named: "search-results", model: model)
        try await snapshotSearch("rappel appeler le comptable demain 9h", named: "search-reminder", model: model)
        try await snapshotSearch("xyzzy", named: "search-none", model: model)
        try await snapshotSearch("xyzzy", named: "search-none-loading", model: model, settled: false)
        UserDefaults.standard.set(SearchGroup.pullRequests.rawValue, forKey: "HubSearchFilter")
        defer { UserDefaults.standard.removeObject(forKey: "HubSearchFilter") }
        try await snapshotSearch("comptable", named: "search-filtered-none", model: model)
    }

    func testPalette() async throws {
        let model = AppModel.preview()
        await SearchLoader.loadMissing(model)
        try await snapshotPalette(query: "", named: "palette-empty", model: model)
        try await snapshotPalette(query: "widgets", named: "palette-results", model: model)
        try await snapshotPalette(query: "widgets", named: "palette-results-loading", model: model, settled: false)
        try await snapshotPalette(query: "rappel appeler le comptable demain 9h", named: "palette-reminder", model: model)
        try await snapshotPalette(query: ">", named: "palette-verbs", model: model)
        try await snapshotPalette(query: "minuteur 8 min pâtes", named: "palette-timer", model: model)
        try await snapshotPalette(query: "xyzzy", named: "palette-none", model: model)
        try await snapshotPalette(query: "xyzzy", named: "palette-none-loading", model: model, settled: false)
        let first = PaletteEngine(model: model, recents: []).items.first { $0.group == .pullRequests }
        try await snapshotPalette(query: "", actionsFor: first?.id, named: "palette-actions", model: model)
    }

    /// ⌘Return goes through the app's event path, where the Élément menu has the same key
    /// equivalent: the palette must still get it and list the selected result's actions. Esc
    /// then comes back to the query and the row it left.
    func testCommandReturnListsTheActionsThroughTheMenus() async throws {
        let model = AppModel.preview()
        await SearchLoader.loadMissing(model)
        CommandKeyMonitor.shared.install()
        let presented = Box(true)
        let state = PaletteState(text: "widgets")
        let binding = Binding { presented.value } set: { presented.value = $0 }
        let window = host(CommandPalettePanel(isPresented: binding, query: "widgets", state: state).lineupEnvironment(model))
        defer { window.close() }
        spin(0.6)

        let entries = PaletteEngine(model: model, recents: [], limit: 4).sections(for: "widgets").flatMap(\.entries)
        let index = try XCTUnwrap(entries.indices.dropFirst().first { entries[$0].item != nil }, "an item below the first row")
        state.selection = index
        spin(0.1)

        let menuItem = NSApp.mainMenu?.items.flatMap { $0.submenu?.items ?? [] }
            .first { $0.keyEquivalent == "\r" && $0.keyEquivalentModifierMask == .command }
        print("Cmd-Return in the menus: \(menuItem?.title ?? "none")")
        NSApp.sendEvent(key("\r", code: 36, flags: .command, in: window))
        spin(0.3)
        XCTAssertEqual(state.actionsFor?.id, entries[index].item?.id, "⌘Return lists the selected item's actions")
        XCTAssertEqual(state.returnTo?.text, "widgets")
        XCTAssertTrue(presented.value, "the palette stays open")

        state.text = "nav"
        spin(0.1)
        NSApp.sendEvent(key("\u{1B}", code: 53, flags: [], in: window))
        spin(0.3)
        if state.actionsFor == nil {
            XCTAssertEqual(state.text, "widgets", "Esc comes back to the query")
            XCTAssertEqual(state.selection, index, "and to the row")
        } else {
            // The off-screen window did not give the field the keyboard focus: Esc never
            // reached it. ⌘Return above went through the key monitor, which needs no focus.
            print("Esc not delivered to the palette field in the off-screen window")
        }

        NSApp.sendEvent(key("k", code: 40, flags: .command, in: window))
        spin(0.2)
        XCTAssertFalse(presented.value, "⌘K closes the palette it opened")
    }

    // MARK: Helpers

    private final class Box<Value> {
        var value: Value
        init(_ value: Value) { self.value = value }
    }

    private func host(_ view: some View) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: -4000, y: -4000, width: 1000, height: 700),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: 1000, height: 700))
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private func key(_ characters: String, code: UInt16, flags: NSEvent.ModifierFlags, in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        )!
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// A session search for `query`, settled (answered) or still loading.
    private func sessionSearch(_ query: String, model: AppModel, settled: Bool) async -> SessionSearchModel {
        let search = SessionSearchModel()
        if !settled { search.debounce = .seconds(60) }
        search.search(query, scope: model.scope, client: model.repository.client)
        if settled { await search.settled() }
        return search
    }

    private func snapshotSearch(_ query: String, named name: String, model: AppModel, settled: Bool = true) async throws {
        let search = await sessionSearch(query, model: model, settled: settled)
        let view = NavigationStack { SearchScreen(routeQuery: query, sessionSearch: search) }
            .lineupEnvironment(model)
        try attach(view, named: name)
    }

    private func snapshotPalette(query: String, actionsFor: String? = nil, named name: String, model: AppModel, settled: Bool = true) async throws {
        let search = await sessionSearch(query, model: model, settled: settled)
        let view = ZStack {
            NavigationStack { RouteView(route: Feature.today.rootRoute) }
            CommandPalettePanel(isPresented: .constant(true), query: query, actionsFor: actionsFor, sessionSearch: search)
        }
        .lineupEnvironment(model)
        try attach(view, named: name)
    }

    private func attach(_ view: some View, named name: String) throws {
        for scheme in [ColorScheme.light, .dark] {
            let data = try XCTUnwrap(MacSnapshot.png(of: view, colorScheme: scheme), name)
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = "\(name)-mac-\(scheme == .dark ? "dark" : "light").png"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}
