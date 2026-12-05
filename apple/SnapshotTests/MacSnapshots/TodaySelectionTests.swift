import AppKit
import HubAPI
import HubCore
import HubStore
import SwiftUI
import XCTest

@testable import Lineup

/// Aujourd'hui on the Mac: every row the list draws can be selected, from the mouse or the
/// arrows, and opens its route in the detail column. Rows built outside a `ForEach` (the meal
/// line, "Dernière séance") and the rows inside "Prêt" were dead once.
@MainActor
final class TodaySelectionTests: XCTestCase {
    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: "TodayReadyExpanded")
    }

    func testEveryRowOfTheInboxIsSelectableAndOpensItsRoute() async throws {
        UserDefaults.standard.set(true, forKey: "TodayReadyExpanded")
        let model = AppModel.preview(MockOptions(clock: .live))
        model.scope = .all
        await model.overview.refresh(scope: .all)
        await model.reminders.refresh()
        await model.meals.refresh(day: LocalDay.today())
        let value = try XCTUnwrap(model.overview.state.value)
        XCTAssertNotNil(value.today.meals, "the fixtures have a meal line")
        XCTAssertNotNil(value.today.lastWorkout, "the fixtures have a last workout")
        XCTAssertFalse(value.ready.isEmpty, "the fixtures have PRs ready to merge")

        let host = HostedList(NavigationStack { RouteView(route: .today(.inbox)) }.lineupEnvironment(model))
        defer { host.close() }
        let table = try XCTUnwrap(host.settle { $0.numberOfRows > 0 }, "the list is drawn")

        var reached: Set<Route> = []
        for row in 0..<table.numberOfRows where host.canSelect(row: row, in: table) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            host.spin(0.05)
            if let detail = model.router.detail { reached.insert(detail) }
        }

        let expected = Self.routes(of: value, scope: .all)
        XCTAssertTrue(reached.contains(.meals(.day(nil))), "the meal line opens the meals of the day")
        let workout = try XCTUnwrap(value.today.lastWorkout)
        XCTAssertTrue(reached.contains(.sport(.history(day: workout.day, week: false))), "Dernière séance opens the history")
        for item in value.ready {
            let route = try XCTUnwrap(TodayMapping.route(for: item))
            XCTAssertTrue(reached.contains(route), "the ready PR \(item.title) can be selected")
        }
        XCTAssertEqual(expected.subtracting(reached), [], "every row of the list opens its route")
    }

    /// The routes of the rows the inbox draws for `scope`, section by section (DESIGN §5).
    private static func routes(of value: Overview, scope: HubCore.Scope) -> Set<Route> {
        let layout = TodayLayout(overview: value, scope: scope, now: HubClock.now)
        var routes: [Route?] = []
        for section in layout.sections {
            switch section {
            case .running: routes += value.running.inScope(scope).map(TodayMapping.route(for:))
            case .hero: break
            case .attention: routes += layout.attention.map(TodayMapping.route(for:))
            case .news: routes += value.news.inScope(scope).prefix(TodayLayout.attentionLimit).map(TodayMapping.route(for:))
            case .sinceYesterday:
                routes += value.sinceYesterday.inScope(scope).prefix(TodayLayout.attentionLimit).map(TodayMapping.route(for:))
            case .today:
                routes += value.today.remindersLater.inScope(scope).map { .reminders(.detail(id: $0.id)) }
                if value.today.meals != nil { routes.append(.meals(.day(nil))) }
                if let workout = value.today.lastWorkout { routes.append(.sport(.history(day: workout.day, week: false))) }
                if !value.today.tasks.inScope(scope).isEmpty { routes.append(.tasks(.list)) }
            case .resume:
                routes += value.recentSessions.inScope(scope).prefix(TodayLayout.resumeLimit)
                    .map { .sessions(.transcript(id: $0.id, message: nil)) }
            case .ready: routes += value.ready.inScope(scope).map(TodayMapping.route(for:))
            }
        }
        return Set(routes.compactMap { $0 })
    }
}

/// A SwiftUI view in an off-screen window, with the AppKit table behind its `List`.
@MainActor
private final class HostedList {
    let window: NSWindow

    init(_ view: some View) {
        window = NSWindow(
            contentRect: CGRect(x: -6000, y: -6000, width: 420, height: 3000),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: 420, height: 3000))
        window.orderFrontRegardless()
    }

    func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// The table once `ready` holds, after a few run loop turns.
    func settle(until ready: (NSTableView) -> Bool) -> NSTableView? {
        for _ in 0..<40 {
            window.contentView?.layoutSubtreeIfNeeded()
            spin(0.1)
            if let table = Self.table(in: window.contentView), ready(table) {
                spin(0.3)
                return table
            }
        }
        return nil
    }

    /// What a click or an arrow key asks the list before it selects a row.
    func canSelect(row: Int, in table: NSTableView) -> Bool {
        if let outline = table as? NSOutlineView, let item = outline.item(atRow: row),
           let delegate = outline.delegate, delegate.responds(to: #selector(NSOutlineViewDelegate.outlineView(_:shouldSelectItem:))) {
            return delegate.outlineView?(outline, shouldSelectItem: item) ?? true
        }
        if let delegate = table.delegate, delegate.responds(to: #selector(NSTableViewDelegate.tableView(_:shouldSelectRow:))) {
            return delegate.tableView?(table, shouldSelectRow: row) ?? true
        }
        return true
    }

    func close() {
        window.orderOut(nil)
        window.close()
    }

    private static func table(in view: NSView?) -> NSTableView? {
        guard let view else { return nil }
        if let table = view as? NSTableView { return table }
        for subview in view.subviews {
            if let table = table(in: subview) { return table }
        }
        return nil
    }
}
