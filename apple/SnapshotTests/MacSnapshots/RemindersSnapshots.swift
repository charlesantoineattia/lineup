import AppKit
import HubAPI
import HubCore
import HubDesign
import HubDesignGallery
import HubStore
import SwiftUI
import XCTest

@testable import Lineup

/// Rappels on the Mac (ARCHITECTURE §9.4), hosted as the app shows them: a sidebar stub, the
/// list as the content column and the detail beside it; sheets and dialogs over that window.
@MainActor
final class RemindersSnapshots: XCTestCase {
    private let plants = "2026-11-03-arroser-les-plantes"

    override func setUp() async throws {
        HubClock.pin(at: RemindersFixtures.now)
    }

    override func tearDown() async throws {
        HubClock.reset()
    }

    func testScreens() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        model.router.showDetail(.reminders(.detail(id: plants)))
        try snapshot(RemindersFixtures.split(list: RemindersRootView(route: .list(space: nil)), detail: plants).lineupEnvironment(model), named: "reminders")
    }

    /// Maintenant, À venir, Expirés with its footer and Terminés, collapsed then open.
    func testWholeList() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        let tall = CGSize(width: 1280, height: 1500)
        let collapsed = RemindersFixtures.split(list: RemindersRootView(route: .list(space: nil)), detail: nil)
        try snapshot(collapsed.lineupEnvironment(model), named: "reminders-expired", size: tall)
        let open = RemindersFixtures.split(list: ReminderListView(space: nil, demo: .past).tint(Color.hub.tint), detail: nil)
        try snapshot(open.lineupEnvironment(model), named: "reminders-past", size: tall)
    }

    func testForms() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        let list = RemindersFixtures.split(list: RemindersRootView(route: .list(space: nil)), detail: nil)
        let plants = plants
        try await sheetSnapshot(
            list.sheet(isPresented: .constant(true)) { NavigationStack { RemindersRootView(route: .edit(id: plants)) } }
                .lineupEnvironment(model),
            named: "reminders-form")
        try await sheetSnapshot(
            list.sheet(isPresented: .constant(true)) { NavigationStack { RemindersRootView(route: .new(space: .pro)) } }
                .lineupEnvironment(model),
            named: "reminders-new")
    }

    /// The form after a `412`: the latest version in the fields, the draft's differences above.
    func testFormChangedElsewhere() async throws {
        var options = MockOptions.fixed
        options.failures = [MockFailure(rule: "PUT /reminders/*=changed_elsewhere")].compactMap { $0 }
        let model = AppModel.preview(options)
        await model.reminders.refresh()
        let reminder = try XCTUnwrap(model.reminders.reminder(id: "2026-11-22-assurance-auto"))
        let form = ReminderFormModel(reminder: reminder, space: reminder.space, today: ReminderText().today)
        form.draft.title = "Assurance auto à résilier"
        form.draft.details = "Comparer avec la mutuelle."
        _ = await form.save(in: model.reminders)
        let list = RemindersFixtures.split(list: RemindersRootView(route: .list(space: nil)), detail: nil)
        try await sheetSnapshot(
            list.sheet(isPresented: .constant(true)) { NavigationStack { ReminderFormView(model: form) } }
                .lineupEnvironment(model),
            named: "reminders-form-412", size: CGSize(width: 1280, height: 1000))
    }

    func testSnoozeSheetAndStopDialog() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        let snooze = RemindersFixtures.split(list: ReminderListView(space: nil, demo: .snooze(plants)).tint(Color.hub.tint), detail: nil)
        try await sheetSnapshot(snooze.lineupEnvironment(model), named: "reminders-snooze", size: CGSize(width: 1280, height: 900))
        // Light only: off screen in dark mode the alert's text turns white, as it should, but its
        // material is drawn white by `cacheDisplay`, so a dark capture would read as a regression.
        let stop = RemindersFixtures.split(list: ReminderListView(space: nil, demo: .stop(plants)).tint(Color.hub.tint), detail: nil)
        try attach(
            await SheetSnapshot.png(of: stop.lineupEnvironment(model), size: CGSize(width: 1280, height: 900), colorScheme: .light),
            name: "reminders-stop", scheme: .light)
    }

    /// A reminder without front matter opens read-only (DESIGN §6.5).
    func testReadOnlyReminder() async throws {
        let stores = RemindersFixtures.stores()
        let client = FrontMatterlessClient(base: MockHubClient(options: .fixed), id: "2026-11-24-sortir-les-poubelles")
        let model = AppModel(mode: .mock(.fixed), client: client, stores: stores, pairing: .paired(host: "mock"))
        await model.reminders.refresh()
        model.router.showDetail(.reminders(.detail(id: client.id)))
        let view = RemindersFixtures.split(list: RemindersRootView(route: .list(space: nil)), detail: client.id)
        try snapshot(view.lineupEnvironment(model), named: "reminders-no-front-matter")
    }

    /// Offline with a cache: the banner, and two writes waiting ("En attente d'envoi").
    func testOfflineWithCacheAndPending() async throws {
        let stores = RemindersFixtures.stores()
        await AppModel(mode: .mock(.fixed), client: MockHubClient(options: .fixed), stores: stores, pairing: .paired(host: "mock"))
            .reminders.refresh()
        var options = MockOptions.fixed
        options.scenario = .offline
        let model = AppModel(mode: .mock(options), client: MockHubClient(options: options), stores: stores, pairing: .paired(host: "mock"))
        await model.reminders.refresh()
        let reminder = try XCTUnwrap(model.reminders.reminder(id: "2026-11-24-sortir-les-poubelles"))
        _ = try await model.reminders.perform(.snooze("2026-11-27 19:30"), on: reminder)
        _ = try await model.reminders.create(ReminderForm(title: "Racheter des ampoules", on: "2026-11-27", space: .perso))
        let view = RemindersFixtures.split(list: RemindersRootView(route: .list(space: nil)), detail: nil)
        try snapshot(view.lineupEnvironment(model), named: "reminders-offline-cache", size: CGSize(width: 1280, height: 1100))
    }

    /// `502` with a cache: read-only, the banner on the list and on the detail.
    func testReadOnlyAfterUpstreamFailure() async throws {
        let stores = RemindersFixtures.stores()
        await AppModel(mode: .mock(.fixed), client: MockHubClient(options: .fixed), stores: stores, pairing: .paired(host: "mock"))
            .reminders.refresh()
        var options = MockOptions.fixed
        options.scenario = .failing
        let model = AppModel(mode: .mock(options), client: MockHubClient(options: options), stores: stores, pairing: .paired(host: "mock"))
        await model.reminders.refresh()
        XCTAssertTrue(model.reminders.isReadOnly)
        model.router.showDetail(.reminders(.detail(id: plants)))
        let view = RemindersFixtures.split(list: RemindersRootView(route: .list(space: nil)), detail: plants)
        try snapshot(view.lineupEnvironment(model), named: "reminders-failing-cache", size: CGSize(width: 1280, height: 900))
    }

    func testLoadingEmptyAndOffline() async throws {
        var slow = MockOptions.fixed
        slow.latency = .seconds(60)
        let loading = AppModel.preview(slow)
        let skeleton = RemindersFixtures.split(list: RemindersRootView(route: .list(space: nil)), detail: nil)
        try snapshot(skeleton.lineupEnvironment(loading), named: "reminders-loading", size: CGSize(width: 1280, height: 700))

        for scenario in [MockOptions.Scenario.empty, .offline] {
            var options = MockOptions.fixed
            options.scenario = scenario
            let model = AppModel.preview(options)
            await model.reminders.refresh()
            let view = RemindersFixtures.split(list: RemindersRootView(route: .list(space: nil)), detail: nil)
            try snapshot(view.lineupEnvironment(model), named: "reminders-\(scenario.rawValue)", size: CGSize(width: 1280, height: 700))
        }
    }

    // MARK: Rendering

    private func snapshot(_ view: some View, named name: String, size: CGSize = CGSize(width: 1280, height: 800)) throws {
        for scheme in [ColorScheme.light, .dark] {
            try attach(MacSnapshot.png(of: view, size: size, colorScheme: scheme), name: name, scheme: scheme)
        }
    }

    private func sheetSnapshot(_ view: some View, named name: String, size: CGSize = CGSize(width: 1280, height: 900)) async throws {
        for scheme in [ColorScheme.light, .dark] {
            try attach(await SheetSnapshot.png(of: view, size: size, colorScheme: scheme), name: name, scheme: scheme)
        }
    }

    private func attach(_ data: Data?, name: String, scheme: ColorScheme) throws {
        let data = try XCTUnwrap(data, name)
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = "\(name)-mac-\(scheme == .dark ? "dark" : "light").png"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

@MainActor
enum RemindersFixtures {
    /// Thursday 26 November 2026, 15:30 in Paris: the fixtures' instant.
    nonisolated static var now: Date {
        if case .fixed(let date) = MockOptions.fixed.clock { return date }
        return Date()
    }

    static func stores() -> HubStores {
        HubStores(location: .temporary(), keychain: KeychainStore(storage: MemorySecretStorage()))
    }

    static func store(_ options: MockOptions = .fixed, stores: HubStores? = nil) -> RemindersStore {
        store(client: MockHubClient(options: options), stores: stores ?? self.stores())
    }

    static func store(client: any HubClientProtocol, stores: HubStores) -> RemindersStore {
        RemindersStore(repository: Repository(client: client, stores: stores, now: { now }))
    }

    /// The Mac window: a sidebar stub, the list as the content column and the detail.
    static func split(list: some View, detail id: String?) -> some View {
        NavigationSplitView {
            List {
                Label { Text(verbatim: "Aujourd'hui") } icon: { Image(systemName: "sun.max") }
                Label { Text(verbatim: "Rappels") } icon: { Image(systemName: "bell") }
            }
            .navigationSplitViewColumnWidth(220)
        } content: {
            list.navigationSplitViewColumnWidth(min: 320, ideal: 380, max: 420)
        } detail: {
            NavigationStack {
                if let id { RemindersRootView(route: .detail(id: id)) }
            }
        }
    }
}

/// The mock, with one reminder turned into a note without front matter.
private struct FrontMatterlessClient: HubClientProtocol {
    let base: MockHubClient
    let id: String

    func fetch<Response: Sendable>(_ endpoint: Endpoint<Response>, ifNoneMatch etag: String?) async throws(APIError) -> Fetched<Response> {
        let fetched = try await base.fetch(endpoint, ifNoneMatch: nil)
        guard case .modified(let value, let etag, let body) = fetched, var list = value as? RemindersResponse,
              let index = list.reminders.firstIndex(where: { $0.id == id })
        else { return fetched }
        list.reminders[index].editable = false
        list.reminders[index].on = ""
        guard let changed = list as? Response else { return fetched }
        return .modified(changed, etag: etag, body: body)
    }

    func perform(_ request: RequestDescriptor) async throws(APIError) -> RawResponse {
        try await base.perform(request)
    }
}

/// The mock, with one reminder left out of the list but still served by `GET /reminders/{id}`.
private struct ListHidingClient: HubClientProtocol {
    let base: MockHubClient
    let id: String

    func fetch<Response: Sendable>(_ endpoint: Endpoint<Response>, ifNoneMatch etag: String?) async throws(APIError) -> Fetched<Response> {
        let fetched = try await base.fetch(endpoint, ifNoneMatch: nil)
        guard case .modified(let value, let etag, let body) = fetched, var list = value as? RemindersResponse else { return fetched }
        list.reminders.removeAll { $0.id == id }
        guard let changed = list as? Response else { return fetched }
        return .modified(changed, etag: etag, body: body)
    }

    func perform(_ request: RequestDescriptor) async throws(APIError) -> RawResponse {
        try await base.perform(request)
    }
}

@Observable @MainActor
private final class SelectionBox {
    var id: String?
}

/// `RemindersPanes` with its selection held outside, as the shell will hold it.
private struct PanesHost: View {
    let box: SelectionBox

    var body: some View {
        RemindersPanes(space: nil, selection: Binding(get: { box.id }, set: { box.id = $0 }))
    }
}

/// The Mac shell's detail column: one view whose reminder follows `Router.detail`.
private struct RouterDetailColumn: View {
    @Environment(Router.self) private var router

    var body: some View {
        NavigationStack {
            if case .reminders(.detail(let id)) = router.detail {
                RemindersRootView(route: .detail(id: id))
            }
        }
    }
}

/// A window with a sheet or a dialog presented, drawn with its sheet on top, without the
/// screen recording permission (the same route as `MacSnapshot`'s hosting window).
@MainActor
enum SheetSnapshot {
    static func png(of view: some View, size: CGSize, colorScheme: ColorScheme) async -> Data? {
        let window = OffscreenWindow(size: size, colorScheme: colorScheme)
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height).environment(\.colorScheme, colorScheme))
        window.makeKeyAndOrderFront(nil)
        defer {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.orderOut(nil)
            window.close()
        }
        // The views' own tasks (a list that loads, then asks its question) need the main actor.
        try? await Task.sleep(for: .seconds(1.2))
        // An alert sheet does not take its parent's forced appearance by itself.
        window.attachedSheet?.appearance = window.appearance
        settle(0.8)
        guard let frame = window.contentView?.superview, let parent = draw(frame) else { return nil }
        let output = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        guard let output else { return nil }
        output.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: output)
        NSGraphicsContext.current?.imageInterpolation = .high
        parent.draw(in: CGRect(origin: .zero, size: size))
        if let sheet = window.attachedSheet, let sheetFrame = sheet.contentView?.superview, let image = draw(sheetFrame) {
            let origin = CGPoint(x: sheet.frame.minX - window.frame.minX, y: sheet.frame.minY - window.frame.minY)
            image.draw(in: CGRect(origin: origin, size: sheet.frame.size))
        }
        NSGraphicsContext.restoreGraphicsState()
        return output.representation(using: .png, properties: [:])
    }

    static func settle(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    }

    private static func draw(_ view: NSView) -> NSBitmapImageRep? {
        blendWithinWindow(view)
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        bitmap.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    /// Off-screen there is nothing behind the window for vibrant views to draw on.
    private static func blendWithinWindow(_ view: NSView) {
        if let effect = view as? NSVisualEffectView {
            effect.blendingMode = .withinWindow
            effect.state = .active
        }
        view.subviews.forEach(blendWithinWindow)
    }
}

/// A key window placed off every screen.
final class OffscreenWindow: NSWindow {
    init(size: CGSize, colorScheme: ColorScheme? = nil) {
        let screens = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
        let base = screens.isNull ? .zero : screens.origin
        super.init(
            contentRect: CGRect(x: base.x - size.width - 4000, y: base.y - size.height - 4000, width: size.width, height: size.height),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        toolbarStyle = .unified
        titleVisibility = .hidden
        animationBehavior = .none
        if let colorScheme { appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua) }
        let app = NSApplication.shared
        if app.activationPolicy() != .regular { app.setActivationPolicy(.regular) }
        app.activate()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// The repeat rules, the form's draft, the French lines, the store and the detail's closing
/// (ARCHITECTURE §10: every store has a test with the mock client: cached, fresh, failed,
/// offline write).
@MainActor
final class RemindersLogicTests: XCTestCase {
    override func setUp() async throws {
        HubClock.pin(at: RemindersFixtures.now)
    }

    override func tearDown() async throws {
        HubClock.reset()
    }

    func testRepeatReadsAndWritesEveryForm() {
        XCTAssertEqual(ReminderRepeat(every: nil), .never)
        XCTAssertEqual(ReminderRepeat(every: "day"), .daily)
        XCTAssertEqual(ReminderRepeat(every: "weekday"), .weekdays)
        XCTAssertEqual(ReminderRepeat(every: "month"), .monthly)
        XCTAssertEqual(ReminderRepeat(every: "3 days"), .everyDays(3))
        XCTAssertEqual(ReminderRepeat(every: "1 day"), .daily)
        XCTAssertEqual(ReminderRepeat(every: "monday, thursday"), .weekly([0, 3]))
        XCTAssertEqual(ReminderRepeat(every: "Friday"), .weekly([4]))
        XCTAssertEqual(ReminderRepeat(every: "every other blue moon"), .unknown("every other blue moon"))
        XCTAssertEqual(ReminderRepeat.weekly([3, 0]).every, "monday, thursday")
        XCTAssertEqual(ReminderRepeat.everyDays(3).every, "3 days")
        XCTAssertEqual(ReminderRepeat.unknown("odd").every, "odd")
    }

    func testDraftKeepsWhatTheFormCannotShow() throws {
        let today = LocalDay(year: 2026, month: 11, day: 26)
        let reminder = Reminder(
            id: "x", space: .pro, title: "Point", on: "2026-11-03 09:15", every: "fortnightly", times: ["08:00"],
            group: "Travail", where: "dev/shop", machine: "mac", details: "Notes")
        let draft = ReminderDraft(reminder, today: today)
        XCTAssertEqual(draft.choice, .asIs)
        XCTAssertTrue(draft.hasTime)
        let form = draft.form
        XCTAssertEqual(form.every, "fortnightly")
        XCTAssertEqual(form.on, "2026-11-03 09:15")
        XCTAssertEqual(form.times, ["08:00"])
        XCTAssertEqual(form.group, "Travail")
        XCTAssertEqual(form.space, .pro)
        XCTAssertEqual(draft.folder, "dev/shop")
    }

    func testDraftChoicesAndChecks() {
        let thursday = LocalDay(year: 2026, month: 11, day: 26)
        var draft = ReminderDraft(today: thursday, space: .perso)
        XCTAssertNotNil(draft.problems[.title])
        draft.title = "  Appeler  "
        XCTAssertTrue(draft.problems.isEmpty)
        XCTAssertEqual(draft.form.title, "Appeler")
        XCTAssertNil(draft.form.every)
        draft.choice = .startWeekday
        XCTAssertEqual(draft.form.every, "thursday")
        draft.choice = .custom
        draft.customMode = .interval
        draft.interval = 3
        XCTAssertEqual(draft.form.every, "3 days")
        draft.hasUntil = true
        draft.until = thursday.adding(days: -1)
        XCTAssertNotNil(draft.problems[.until])
        let weekly = ReminderDraft(
            Reminder(id: "y", title: "Plantes", on: "2026-11-03", every: "monday, thursday"), today: thursday)
        XCTAssertEqual(weekly.choice, .custom)
        XCTAssertEqual(weekly.customDays, [0, 3])
    }

    func testFrenchLines() {
        let text = ReminderText(today: LocalDay(year: 2026, month: 11, day: 26))
        XCTAssertEqual(text.day(LocalDay(year: 2026, month: 11, day: 27)), "demain")
        XCTAssertEqual(text.day(LocalDay(year: 2026, month: 11, day: 27 + 1)), "sam.")
        XCTAssertEqual(text.repetition(.weekly([0, 3])), "chaque lundi et jeudi")
        XCTAssertEqual(text.repetition(.everyDays(3)), "tous les 3 jours")
        let reminder = Reminder(id: "z", state: .later, title: "Assurance", on: "2026-12-05", until: "2026-12-12")
        XCTAssertEqual(text.context(for: reminder), ["5 déc.", "jusqu’au 12 déc."])
        let repeating = Reminder(
            id: "w", state: .later, title: "Point", on: "2026-11-02 09:15", every: "weekday", times: ["09:15", "14:00"],
            next: "2026-11-27 09:15", done: "2026-11-26")
        // "prochain : …" comes right after the rule; the times stay in the detail.
        let plain = text.context(for: repeating).map { $0.replacing("\u{00A0}", with: " ").replacing("\u{202F}", with: " ") }
        XCTAssertEqual(plain, ["en semaine", "prochain : demain 9 h 15", "fait aujourd’hui"])
        XCTAssertEqual(text.nextMonday(keeping: repeating).description, "2026-11-30 09:15")
        XCTAssertEqual(text.tomorrow(keeping: reminder).description, "2026-11-27")
    }

    func testSectionsAndGroups() {
        let sections = ReminderSections([
            Reminder(id: "a", state: .due, title: "A", on: "2026-11-26"),
            Reminder(id: "b", state: .later, title: "B", on: "2026-11-27", group: "Maison"),
            Reminder(id: "c", state: .later, title: "C", on: "2026-11-28", machine: "mac"),
            Reminder(id: "d", state: .later, title: "D", on: "2026-11-29"),
            Reminder(id: "e", state: .past, title: "E", on: "2026-11-20", closed: "2026-11-24 17:02"),
        ])
        XCTAssertEqual(sections.open.map(\.kind), [.now, .later])
        XCTAssertEqual(sections.open[1].groups.map(\.name), ["Général", "Maison", "mac seulement"])
        XCTAssertEqual(sections.open[1].groups.map(\.key), ["general", "group:maison", "machine:mac"])
        XCTAssertEqual(Set(sections.open.flatMap(\.groups).map(\.id)).count, 4, "ids stay unique across sections")
        XCTAssertEqual(sections.past.map(\.id), ["e"])
    }

    func testSnoozeMovesTheNextTimeOfARepeatingReminder() {
        let reminder = Reminder(
            id: "r", state: .due, title: "Plantes", on: "2026-11-03 19:00", every: "monday, thursday", next: "2026-11-26 19:00")
        let snoozed = RemindersStore.applying(.snooze("2026-11-27 19:00"), to: reminder, now: RemindersFixtures.now)
        XCTAssertEqual(snoozed.next, "2026-11-27 19:00")
        XCTAssertEqual(snoozed.state, .later)
    }

    // MARK: Store

    func testFreshThenCachedWhenOffline() async throws {
        let stores = RemindersFixtures.stores()
        let online = RemindersFixtures.store(stores: stores)
        await online.refresh()
        XCTAssertTrue(online.state.isFresh)
        XCTAssertTrue(online.reminders.contains { $0.state == .past }, "Terminés need the closed ones")

        var offline = MockOptions.fixed
        offline.scenario = .offline
        let later = RemindersFixtures.store(offline, stores: stores)
        await later.refresh()
        XCTAssertEqual(later.state.error?.isConnectivity, true)
        XCTAssertEqual(later.reminders.count, online.reminders.count, "the cached copy stays on screen")
    }

    func testFailedWithoutCache() async {
        var failing = MockOptions.fixed
        failing.scenario = .failing
        let store = RemindersFixtures.store(failing)
        await store.refresh()
        XCTAssertNotNil(store.state.error)
        XCTAssertNil(store.state.value)
        XCTAssertTrue(store.isReadOnly)
    }

    func testDoneIsSentAndUndoTakesItBack() async throws {
        let store = RemindersFixtures.store()
        await store.refresh()
        let reminder = try XCTUnwrap(store.reminder(id: "2026-11-20-appeler-le-comptable"))
        store.stage(.done(stop: false), on: reminder)
        XCTAssertEqual(store.reminder(id: reminder.id)?.state, .past)
        store.unstage(reminder.id)
        XCTAssertEqual(store.reminder(id: reminder.id)?.state, .due)

        store.stage(.done(stop: false), on: reminder)
        let outcome = try await store.commit(.done(stop: false), on: reminder)
        guard case .sent(let sent) = outcome else { return XCTFail("expected sent") }
        XCTAssertEqual(sent?.state, .past)
        XCTAssertTrue(store.overrides.isEmpty)
    }

    func testOfflineWriteWaitsInTheOutbox() async throws {
        let stores = RemindersFixtures.stores()
        await RemindersFixtures.store(stores: stores).refresh()
        var options = MockOptions.fixed
        options.scenario = .offline
        let store = RemindersFixtures.store(options, stores: stores)
        await store.refresh()
        let reminder = try XCTUnwrap(store.reminder(id: "2026-11-24-sortir-les-poubelles"))
        store.stage(.delete, on: reminder)
        let outcome = try await store.commit(.delete, on: reminder)
        guard case .queued = outcome else { return XCTFail("expected queued") }
        XCTAssertTrue(store.queued.contains(reminder.id))
        XCTAssertNil(store.reminder(id: reminder.id))
        let pending = await stores.outbox.pending
        XCTAssertEqual(pending.count, 1)

        let created = try await store.create(ReminderForm(title: "Hors ligne", on: "2026-11-27"))
        guard case .queued = created else { return XCTFail("expected queued") }
        XCTAssertTrue(store.reminders.contains { $0.title == "Hors ligne" })
    }

    /// Queued offline, replayed once the network is back, then refreshed: nothing is left
    /// pending, the server's copy shows, and the reminder created offline shows once.
    func testOutboxReplayIsSettledOnRefresh() async throws {
        let stores = RemindersFixtures.stores()
        let client = MockHubClient(options: .fixed)
        let store = RemindersFixtures.store(client: client, stores: stores)
        await store.refresh()
        await client.setOffline(true)
        let reminder = try XCTUnwrap(store.reminder(id: "2026-11-24-sortir-les-poubelles"))
        _ = try await store.perform(.snooze("2026-11-27 19:30"), on: reminder)
        _ = try await store.create(ReminderForm(title: "Hors ligne", on: "2026-11-27"))
        XCTAssertEqual(store.queued.count, 2)
        XCTAssertEqual(store.reminder(id: reminder.id)?.on, "2026-11-27 19:30")

        await client.setOffline(false)
        let flushed = await stores.outbox.flush(using: client)
        XCTAssertEqual(flushed.sent.count, 2)
        await store.refresh()

        XCTAssertTrue(store.queued.isEmpty, "no row says En attente d'envoi any more")
        XCTAssertTrue(store.overrides.isEmpty)
        XCTAssertTrue(store.created.isEmpty)
        XCTAssertEqual(store.reminders.filter { $0.title == "Hors ligne" }.count, 1)
        XCTAssertFalse(store.reminders.contains { RemindersStore.isLocal($0.id) })
        XCTAssertEqual(store.reminder(id: reminder.id)?.on, "2026-11-27 19:30", "the server's copy, snoozed")
    }

    /// A replayed write the hub refused: the row goes back and "Échec de l'envoi" is reported.
    func testRefusedReplayRevertsTheRow() async throws {
        let stores = RemindersFixtures.stores()
        let client = MockHubClient(options: .fixed)
        let store = RemindersFixtures.store(client: client, stores: stores)
        await store.refresh()
        await client.setOffline(true)
        let reminder = try XCTUnwrap(store.reminder(id: "2026-11-24-sortir-les-poubelles"))
        _ = try await store.perform(.snooze("2026-11-27 19:30"), on: reminder)

        await client.setOffline(false)
        await client.fail("POST /reminders/*/snooze", with: .notFound)
        let flushed = await stores.outbox.flush(using: client)
        XCTAssertEqual(flushed.failed.count, 1)
        await store.refresh()

        XCTAssertTrue(store.queued.isEmpty)
        XCTAssertEqual(store.reminder(id: reminder.id)?.on, reminder.on)
        XCTAssertEqual(store.failedSends, [RemindersCopy.outboxLabel(reminder.title)])
        store.acknowledgeFailures()
        XCTAssertTrue(store.failedSends.isEmpty)
    }

    /// After a relaunch the outbox still holds the writes: the marks come back with it.
    func testPendingWritesSurviveARelaunch() async throws {
        let stores = RemindersFixtures.stores()
        let client = MockHubClient(options: .fixed)
        let first = RemindersFixtures.store(client: client, stores: stores)
        await first.refresh()
        await client.setOffline(true)
        let reminder = try XCTUnwrap(first.reminder(id: "2026-11-24-sortir-les-poubelles"))
        _ = try await first.perform(.snooze("2026-11-27 19:30"), on: reminder)
        _ = try await first.create(ReminderForm(title: "Hors ligne", on: "2026-11-27"))
        let doomed = try XCTUnwrap(first.reminder(id: "2026-11-20-appeler-le-comptable"))
        _ = try await first.perform(.delete, on: doomed)

        let relaunched = RemindersFixtures.store(client: client, stores: stores)
        await relaunched.refresh()
        XCTAssertTrue(relaunched.queued.contains(reminder.id))
        XCTAssertNil(relaunched.reminder(id: doomed.id), "a queued delete stays hidden")
        let local = try XCTUnwrap(relaunched.reminders.first { $0.title == "Hors ligne" })
        XCTAssertTrue(RemindersStore.isLocal(local.id))
        XCTAssertTrue(relaunched.queued.contains(local.id))
    }

    /// A reminder created offline only offers to be dropped, which abandons its creation.
    func testLocalReminderCanOnlyBeDropped() async throws {
        let stores = RemindersFixtures.stores()
        let client = MockHubClient(options: .fixed)
        let model = AppModel(mode: .mock(.fixed), client: client, stores: stores, pairing: .paired(host: "mock"))
        let store = model.reminders
        await store.refresh()
        await client.setOffline(true)
        _ = try await store.create(ReminderForm(title: "Hors ligne", on: "2026-11-27"))
        let local = try XCTUnwrap(store.reminders.first { $0.title == "Hors ligne" })
        let actions = ReminderActions(store: store, toasts: model.toasts, router: model.router, prompts: ReminderPrompts(), reduceMotion: false)
        let offer = actions.offer(for: local)
        XCTAssertTrue(offer.delete)
        XCTAssertFalse(offer.complete || offer.snooze || offer.edit || offer.move || offer.delegate || offer.stop)

        store.stage(.delete, on: local)
        _ = try await store.commit(.delete, on: local)
        let pending = await stores.outbox.pending
        XCTAssertTrue(pending.isEmpty, "the creation is abandoned, not sent")
        XCTAssertFalse(store.reminders.contains { $0.id == local.id })
        XCTAssertTrue(store.queued.isEmpty)
    }

    /// DESIGN §10: the form takes the latest version and keeps the draft beside it.
    func testChangedElsewhereShowsTheLatestVersionBesideTheDraft() async throws {
        var options = MockOptions.fixed
        options.failures = [MockFailure(rule: "PUT /reminders/*=changed_elsewhere")].compactMap { $0 }
        let store = RemindersFixtures.store(options)
        await store.refresh()
        let reminder = try XCTUnwrap(store.reminder(id: "2026-11-22-assurance-auto"))
        let form = ReminderFormModel(reminder: reminder, space: reminder.space, today: ReminderText().today)
        form.draft.title = "Assurance auto à résilier"
        form.draft.details = "Comparer avec la mutuelle."

        let outcome = await form.save(in: store)
        XCTAssertNil(outcome, "the sheet stays up")
        XCTAssertEqual(store.reminder(id: reminder.id)?.title, reminder.title, "the change is taken back")
        XCTAssertEqual(form.generalError, ErrorCopy.message(for: .changedElsewhere))
        XCTAssertEqual(form.draft.title, "Renouveler l'assurance auto", "the form holds the latest version")
        XCTAssertEqual(form.draftDifferences.first, .title)
        XCTAssertTrue(form.draftDifferences.contains(.details))
        XCTAssertFalse(form.draftDifferences.contains(.space))
        XCTAssertTrue(form.isDirty)

        form.takeBack(.title)
        XCTAssertEqual(form.draft.title, "Assurance auto à résilier")
        XCTAssertFalse(form.draftDifferences.contains(.title))
    }

    func testSaveWhileOfflineSaysItIsQueued() async throws {
        let stores = RemindersFixtures.stores()
        let client = MockHubClient(options: .fixed)
        let store = RemindersFixtures.store(client: client, stores: stores)
        await store.refresh()
        await client.setOffline(true)
        let form = ReminderFormModel(reminder: nil, space: .perso, today: ReminderText().today)
        form.draft.title = "Hors ligne"
        guard case .queued? = await form.save(in: store) else { return XCTFail("expected queued") }
    }

    /// A `412` after a change elsewhere to a field the user left alone: only what they changed is
    /// offered back, so "Reprendre" never undoes the other change.
    func testChangedElsewhereOffersBackOnlyWhatTheUserChanged() async throws {
        let client = MockHubClient(options: .fixed)
        let store = RemindersFixtures.store(client: client, stores: RemindersFixtures.stores())
        await store.refresh()
        let id = "2026-11-22-assurance-auto"
        let reminder = try XCTUnwrap(store.reminder(id: id))
        let form = ReminderFormModel(reminder: reminder, space: reminder.space, today: ReminderText().today)
        form.draft.title = "Assurance auto à résilier"

        let computer = RemindersFixtures.store(client: client, stores: RemindersFixtures.stores())
        await computer.refresh()
        _ = try await computer.perform(.snooze("2026-12-09"), on: try XCTUnwrap(computer.reminder(id: id)))

        let outcome = await form.save(in: store)
        XCTAssertNil(outcome, "the sheet stays up")
        XCTAssertEqual(form.draft.start, LocalDay(year: 2026, month: 12, day: 9), "the form holds the snoozed date")
        XCTAssertEqual(form.draftDifferences, [.title], "the old date is not offered back")
    }

    /// Offline, a reminder with a queued write offers no edit, move or snooze: once the first
    /// write is replayed its cached `rev` is stale. After the replay and a refresh they are back.
    func testQueuedReminderOffersNoEditUntilItsWriteIsReplayed() async throws {
        let stores = RemindersFixtures.stores()
        let client = MockHubClient(options: .fixed)
        let model = AppModel(mode: .mock(.fixed), client: client, stores: stores, pairing: .paired(host: "mock"))
        let store = model.reminders
        await store.refresh()
        let actions = ReminderActions(store: store, toasts: model.toasts, router: model.router, prompts: ReminderPrompts(), reduceMotion: false)
        let id = "2026-11-24-sortir-les-poubelles"
        await client.setOffline(true)
        _ = try await store.perform(.snooze("2026-11-27 19:30"), on: try XCTUnwrap(store.reminder(id: id)))

        let queued = actions.offer(for: try XCTUnwrap(store.reminder(id: id)))
        XCTAssertFalse(queued.edit || queued.move || queued.snooze || queued.complete || queued.stop)
        XCTAssertTrue(queued.delete)

        await client.setOffline(false)
        let flushed = await stores.outbox.flush(using: client)
        XCTAssertEqual(flushed.sent.count, 1)
        await store.refresh()
        let replayed = try XCTUnwrap(store.reminder(id: id))
        XCTAssertTrue(actions.offer(for: replayed).edit)

        var edit = ReminderDraft(replayed, today: ReminderText().today)
        edit.title = "Sortir les poubelles jaunes"
        guard case .sent(let sent) = try await store.perform(.update(edit.form, rev: replayed.rev), on: replayed) else {
            return XCTFail("expected sent")
        }
        XCTAssertEqual(sent?.title, "Sortir les poubelles jaunes")
        XCTAssertEqual(sent?.on, "2026-11-27 19:30", "the snooze replayed first is kept")
    }

    /// "Déplacer vers Pro" carries the cached `rev`: a change made elsewhere is not overwritten,
    /// "Modifié ailleurs" shows and the list is refreshed.
    func testMoveAfterAChangeElsewhereRefreshesInsteadOfOverwriting() async throws {
        let client = MockHubClient(options: .fixed)
        let model = AppModel(mode: .mock(.fixed), client: client, stores: RemindersFixtures.stores(), pairing: .paired(host: "mock"))
        await model.reminders.refresh()
        let id = "2026-11-22-assurance-auto"
        let reminder = try XCTUnwrap(model.reminders.reminder(id: id))

        let computer = RemindersFixtures.store(client: client, stores: RemindersFixtures.stores())
        await computer.refresh()
        _ = try await computer.perform(.snooze("2026-12-09"), on: try XCTUnwrap(computer.reminder(id: id)))

        ReminderActions(store: model.reminders, toasts: model.toasts, router: model.router, prompts: ReminderPrompts(), reduceMotion: false)
            .move(reminder)
        try await Task.sleep(for: .seconds(1))
        let shown = try XCTUnwrap(model.reminders.reminder(id: id))
        XCTAssertEqual(shown.space, reminder.space, "not moved over the newer version")
        XCTAssertEqual(shown.on, "2026-12-09", "the list shows the change made elsewhere")
        XCTAssertEqual(model.toasts.current?.message, ErrorCopy.message(for: .changedElsewhere))
    }

    // MARK: The detail closes

    func testDetailClosesWhenDeleted() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        let id = "2026-11-20-appeler-le-comptable"
        let reminder = try XCTUnwrap(model.reminders.reminder(id: id))
        model.router.showDetail(.reminders(.detail(id: id)))
        let window = host(NavigationStack { RemindersRootView(route: .detail(id: id)) }.lineupEnvironment(model))
        defer { window.close() }
        SheetSnapshot.settle(0.6)
        model.reminders.stage(.delete, on: reminder)
        SheetSnapshot.settle(0.6)
        XCTAssertNil(model.router.detail, "the detail closes when its reminder is deleted")
    }

    func testDetailClosesWhenADeleteIsCommitted() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        let id = "2026-11-24-sortir-les-poubelles"
        let reminder = try XCTUnwrap(model.reminders.reminder(id: id))
        model.router.showDetail(.reminders(.detail(id: id)))
        let window = host(NavigationStack { RemindersRootView(route: .detail(id: id)) }.lineupEnvironment(model))
        defer { window.close() }
        SheetSnapshot.settle(0.6)
        _ = try await model.reminders.perform(.delete, on: reminder)
        SheetSnapshot.settle(0.6)
        XCTAssertNil(model.router.detail)
    }

    func testDetailClosesWhenAOneOffIsDone() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        let id = "2026-11-20-appeler-le-comptable"
        let reminder = try XCTUnwrap(model.reminders.reminder(id: id))
        model.router.showDetail(.reminders(.detail(id: id)))
        let window = host(NavigationStack { RemindersRootView(route: .detail(id: id)) }.lineupEnvironment(model))
        defer { window.close() }
        SheetSnapshot.settle(0.6)
        model.reminders.stage(.done(stop: false), on: reminder)
        SheetSnapshot.settle(0.6)
        XCTAssertNil(model.router.detail)
    }

    func testDetailStaysOpenForADoneRepeatingReminder() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        let id = "2026-11-03-arroser-les-plantes"
        let reminder = try XCTUnwrap(model.reminders.reminder(id: id))
        model.router.showDetail(.reminders(.detail(id: id)))
        let window = host(NavigationStack { RemindersRootView(route: .detail(id: id)) }.lineupEnvironment(model))
        defer { window.close() }
        SheetSnapshot.settle(0.6)
        model.reminders.stage(.done(stop: false), on: reminder)
        SheetSnapshot.settle(0.6)
        XCTAssertEqual(model.router.detail, .reminders(.detail(id: id)))
    }

    /// A `404`: "Introuvable : …", the list refreshed, and back to it (DESIGN §10).
    func testDetailOfAMissingReminderReturnsToTheList() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        let id = "2026-01-01-nowhere"
        model.router.showDetail(.reminders(.detail(id: id)))
        let window = host(NavigationStack { RemindersRootView(route: .detail(id: id)) }.lineupEnvironment(model))
        defer { window.close() }
        // The detail's own task loads and fails: the main actor has to be free for it to run.
        try await Task.sleep(for: .seconds(1))
        SheetSnapshot.settle(0.3)
        XCTAssertNil(model.router.detail)
        XCTAssertEqual(model.toasts.current?.message, ErrorCopy.message(for: .notFound))
    }

    /// The Mac's detail column keeps its view and swaps the id: a deep link to a reminder the
    /// list does not hold yet loads it, even while another reminder was shown.
    func testDetailColumnLoadsAReminderTheListDoesNotHold() async throws {
        let hidden = "2026-11-22-assurance-auto"
        let client = ListHidingClient(base: MockHubClient(options: .fixed), id: hidden)
        let model = AppModel(mode: .mock(.fixed), client: client, stores: RemindersFixtures.stores(), pairing: .paired(host: "mock"))
        await model.reminders.refresh()
        XCTAssertNil(model.reminders.reminder(id: hidden))
        let shown = "2026-11-03-arroser-les-plantes"
        model.router.showDetail(.reminders(.detail(id: shown)))
        let window = host(RouterDetailColumn().lineupEnvironment(model))
        defer { window.close() }
        SheetSnapshot.settle(0.6)

        model.router.showDetail(.reminders(.detail(id: hidden)))
        try await Task.sleep(for: .seconds(1))
        SheetSnapshot.settle(0.3)
        XCTAssertEqual(model.router.detail, .reminders(.detail(id: hidden)), "the detail stays open")
        XCTAssertNotNil(model.reminders.reminder(id: hidden), "and loads the reminder")
    }

    /// `RemindersPanes` clears its selection when the selected reminder leaves, so the pane shows
    /// "Rien de sélectionné." instead of an empty detail (and folding pushes nothing).
    func testPanesClearTheSelectionWhenTheSelectedReminderIsDeleted() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        let id = "2026-11-20-appeler-le-comptable"
        let reminder = try XCTUnwrap(model.reminders.reminder(id: id))
        let box = SelectionBox()
        box.id = id
        let window = host(PanesHost(box: box).lineupEnvironment(model))
        defer { window.close() }
        SheetSnapshot.settle(0.8)
        XCTAssertEqual(box.id, id)
        ReminderActions(store: model.reminders, toasts: model.toasts, router: model.router, prompts: ReminderPrompts(), reduceMotion: true)
            .delete(reminder)
        SheetSnapshot.settle(0.8)
        XCTAssertNil(box.id, "the selection is cleared")
    }

    func testPanesClearTheSelectionWhenTheSelectedOneOffIsDone() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        let id = "2026-11-20-appeler-le-comptable"
        let reminder = try XCTUnwrap(model.reminders.reminder(id: id))
        let box = SelectionBox()
        box.id = id
        let window = host(PanesHost(box: box).lineupEnvironment(model))
        defer { window.close() }
        SheetSnapshot.settle(0.8)
        model.reminders.stage(.done(stop: false), on: reminder)
        SheetSnapshot.settle(0.8)
        XCTAssertNil(box.id)
    }

    // MARK: Keys, in a key window

    func testFormSavesOnCommandSAndOnReturn() async throws {
        for (characters, flags, keyCode) in [("s", NSEvent.ModifierFlags.command, UInt16(1)), ("\r", [], UInt16(36))] {
            let model = AppModel.preview()
            await model.reminders.refresh()
            let id = "2026-11-03-arroser-les-plantes"
            let reminder = try XCTUnwrap(model.reminders.reminder(id: id))
            let view = Color.clear.sheet(isPresented: .constant(true)) {
                NavigationStack { ReminderFormView(reminder: reminder, space: reminder.space) }
            }
            let sheet = try await presentSheet(view.lineupEnvironment(model))
            defer { sheet.parent.close() }
            XCTAssertTrue(press(characters, flags: flags, keyCode: keyCode, in: sheet.sheet), "\(characters.debugDescription) is handled")
            try await Task.sleep(for: .seconds(1))
            SheetSnapshot.settle(0.3)
            XCTAssertEqual(model.toasts.current?.message, RemindersCopy.string("reminders.toast.saved"), characters.debugDescription)
        }
    }

    func testSnoozeSheetConfirmsOnReturn() async throws {
        let model = AppModel.preview()
        await model.reminders.refresh()
        let id = "2026-11-03-arroser-les-plantes"
        let sheet = try await presentSheet(ReminderListView(space: nil, demo: .snooze(id)).lineupEnvironment(model))
        defer { sheet.parent.close() }
        XCTAssertTrue(model.reminders.overrides.isEmpty)
        XCTAssertTrue(press("\r", flags: [], keyCode: 36, in: sheet.sheet))
        SheetSnapshot.settle(0.4)
        XCTAssertFalse(model.reminders.overrides.isEmpty, "Reporter ran")
    }

    private func presentSheet(_ view: some View) async throws -> (parent: NSWindow, sheet: NSWindow) {
        let window = OffscreenWindow(size: CGSize(width: 900, height: 800))
        window.contentView = NSHostingView(rootView: view.frame(width: 900, height: 800))
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .seconds(1.2))
        SheetSnapshot.settle(0.4)
        let sheet = try XCTUnwrap(window.attachedSheet, "the sheet is up")
        sheet.makeKey()
        return (window, sheet)
    }

    /// The key goes through `performKeyEquivalent`, as `NSApplication` sends it, then `keyDown`.
    private func press(_ characters: String, flags: NSEvent.ModifierFlags, keyCode: UInt16, in window: NSWindow) -> Bool {
        guard let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: keyCode)
        else { return false }
        if window.performKeyEquivalent(with: event) { return true }
        window.sendEvent(event)
        return false
    }

    private func host(_ view: some View) -> NSWindow {
        let window = OffscreenWindow(size: CGSize(width: 700, height: 800))
        window.contentView = NSHostingView(rootView: view)
        window.orderFront(nil)
        return window
    }
}
