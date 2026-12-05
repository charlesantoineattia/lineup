import HubAPI
import HubCore
import HubDesign
@testable import HubIntents
import HubStore
import XCTest

/// The widget models on the fixtures (Thursday 26 November 2026, 15:30 in Paris).
final class WidgetLoaderTests: XCTestCase {
    private let paris = TimeZone(identifier: "Europe/Paris") ?? .current

    private func loader(_ scenario: MockOptions.Scenario = .standard) -> WidgetLoader {
        var options = MockOptions.fixed
        options.scenario = scenario
        return WidgetLoader(runtime: .demo(options), timeZone: paris)
    }

    func testAttentionKeepsTheOverviewOrderAndCounts() async {
        let model = await loader().attention(scope: .all)
        XCTAssertEqual(model.availability, .ready)
        XCTAssertEqual(model.count, 13)
        XCTAssertEqual(model.rows.count, 6)
        XCTAssertEqual(model.rows.first?.title, "Stabiliser le test e2e du paiement")
        XCTAssertEqual(model.pullRequestCount, 4)
        XCTAssertEqual(model.upcoming?.title, "Sortir les poubelles")
    }

    func testReminderRowsCarryTheirCheckbox() async {
        let model = await loader().attention(scope: .perso)
        XCTAssertTrue(model.rows.allSatisfy { $0.space == .perso })
        XCTAssertTrue(model.rows.contains { $0.reminderID == "2026-11-01-vitamines" })
    }

    func testRemindersOfTheDayPutDueFirstThenLaterToday() async {
        let model = await loader().reminders(scope: .all)
        XCTAssertEqual(model.rows.map(\.title).first, "Prendre les vitamines")
        XCTAssertEqual(model.rows.last?.title, "Sortir les poubelles")
        XCTAssertEqual(model.dueCount, 3)
        XCTAssertFalse(model.rows.contains { $0.title == "Préparer le point d'équipe" })
        XCTAssertEqual(model.next?.title, "Préparer le point d'équipe")
    }

    func testMealsAndWorkoutOnTheFixtures() async {
        let meals = await loader().meals()
        XCTAssertEqual(meals.day, LocalDay(year: 2026, month: 11, day: 26))
        XCTAssertGreaterThan(meals.meals, 0)
        let workout = await loader().workout()
        XCTAssertEqual(workout.todayIndex, 3)
        XCTAssertEqual(workout.week, [false, true, false, false, false, false, false])
        XCTAssertEqual(workout.next, .start(guideID: "programme-haut-du-corps", session: 1, name: "Séance B"))
    }

    func testUnpairedAndFailingStates() async {
        let unpaired = await loader(.unpaired).attention(scope: .all)
        XCTAssertEqual(unpaired.availability, .unpaired)
        let failing = await loader(.failing).reminders(scope: .all)
        XCTAssertEqual(failing.availability, .unavailable)
    }

    func testSentenceAndHours() {
        XCTAssertEqual(WidgetCopy.sentence(0), "Rien ne t’attend.")
        XCTAssertEqual(WidgetCopy.sentence(1), "Une chose t’attend.")
        XCTAssertEqual(WidgetCopy.sentence(3), "3 choses t’attendent.")
        var calendar = Calendar.hub
        calendar.timeZone = paris
        let date = LocalDay(year: 2026, month: 11, day: 26).instant(at: LocalTime(hour: 19, minute: 30), in: paris)
        XCTAssertEqual(WidgetCopy.hour(date, calendar: calendar), "19 h 30")
        XCTAssertEqual(WidgetCopy.hour(date.addingTimeInterval(-1800), calendar: calendar), "19 h")
    }

    func testLinksFollowDesignDeepLinks() {
        XCTAssertEqual(HubLinks.workout(guideID: "programme-haut-du-corps", session: 1).absoluteString, "hub://workout/programme-haut-du-corps/1")
        XCTAssertEqual(HubLinks.meals(LocalDay(year: 2026, month: 11, day: 26), new: .photo).absoluteString, "hub://meals/2026-11-26?new=photo")
        XCTAssertEqual(HubLinks.pullRequest("widgets-412-117f2240").absoluteString, "hub://pr/widgets-412-117f2240")
        XCTAssertEqual(HubLinks.newReminder(space: .pro).absoluteString, "hub://reminders?new=1&space=pro")
        XCTAssertEqual(HubLinks.newReminder(space: nil).absoluteString, "hub://reminders?new=1")
    }

    /// The app (one `HubStores`) and the widget extension (another, on the same folder) never
    /// share the outbox file: an offline "Fait" waits in `PendingWrites`, survives the app's
    /// next outbox save, keeps the reminder hidden, and moves into the app's outbox on import.
    func testAnOfflineFaitWaitsOutsideTheAppOutbox() async throws {
        let location = StorageLocation.temporary()
        let app = HubStores(location: location, keychain: KeychainStore(storage: MemorySecretStorage()))
        try await app.outbox.enqueue(Routes.Reminders.done("app-side").descriptor, label: "app")
        var options = MockOptions.fixed
        options.scenario = .offline
        let widget = IntentRuntime.demo(options, location: location)
        let id = "2026-11-01-vitamines"

        let delivery = try await widget.write(Routes.Reminders.done(id), label: "Fait", completesReminder: id)
        guard case .pending = delivery else { return XCTFail("an offline write waits") }
        try await app.outbox.enqueue(Routes.Reminders.done("app-later").descriptor, label: "app 2")

        XCTAssertEqual(widget.pendingWrites.entries.map(\.label), ["Fait"])
        XCTAssertTrue(widget.completedReminders(at: Date()).contains(id))
        let reread = HubStores(location: location, keychain: KeychainStore(storage: MemorySecretStorage()))
        let onDisk = await reread.outbox.all.map(\.label)
        XCTAssertEqual(onDisk, ["app", "app 2"])

        let moved = await widget.pendingWrites.importInto(app.outbox)
        XCTAssertEqual(moved, 1)
        let labels = await app.outbox.all.map(\.label)
        XCTAssertEqual(labels, ["app", "app 2", "Fait"])
        XCTAssertTrue(widget.pendingWrites.entries.isEmpty)
        XCTAssertFalse(widget.pendingWrites.completedReminders.contains(id))
    }

    func testAWaitingWriteGoesAfterTheOnesBeforeIt() async throws {
        var options = MockOptions.fixed
        options.scenario = .offline
        let offline = IntentRuntime.demo(options, location: .temporary())
        _ = try await offline.write(Routes.Reminders.done("a"), label: "a")
        let online = IntentRuntime(
            repository: Repository(client: MockHubClient(options: .fixed), stores: offline.stores), connection: .demo,
            pendingWrites: offline.pendingWrites)
        let delivery = try await online.write(Routes.Reminders.done("2026-11-01-vitamines"), label: "b")
        guard case .sent = delivery else { return XCTFail("online, the queue is flushed then the write sent") }
        XCTAssertTrue(online.pendingWrites.entries.isEmpty)
    }

    func testRemindersTurnDueAsTheClockMoves() async {
        let model = await loader().reminders(scope: .all)
        guard let later = model.rows.first(where: { !$0.isDue && $0.at != nil }), let at = later.at else {
            return XCTFail("the fixtures have a reminder later today")
        }
        let then = model.at(at.addingTimeInterval(60))
        XCTAssertEqual(then.now, at.addingTimeInterval(60))
        XCTAssertTrue(then.rows.first { $0.id == later.id }?.isDue ?? false)
        XCTAssertEqual(then.dueCount, model.dueCount + 1)
        XCTAssertEqual(then.rows.prefix(then.dueCount).filter(\.isDue).count, then.dueCount)
    }

    func testDataTimeTurnsStaleAfterAnHour() async {
        let model = await loader().meals()
        guard let dataTime = model.dataTime else { return XCTFail("the fixtures carry a data time") }
        XCTAssertEqual(model.staleDate, dataTime.addingTimeInterval(3601))
        XCTAssertNil(model.at(dataTime.addingTimeInterval(7200)).staleDate)
        let workout = await loader().workout()
        XCTAssertNotNil(workout.dataTime)
    }

    func testFocusEndingRestoresTheScopeFromBefore() {
        FocusScope.end()
        _ = FocusScope.takeChange(current: .all)
        FocusScope.apply(.pro)
        XCTAssertEqual(FocusScope.active, .pro)
        XCTAssertEqual(FocusScope.takeChange(current: .perso), .pro)
        XCTAssertNil(FocusScope.takeChange(current: .pro))
        FocusScope.end()
        XCTAssertNil(FocusScope.active)
        XCTAssertEqual(FocusScope.takeChange(current: .pro), .perso)
        XCTAssertNil(FocusScope.takeChange(current: .perso))
    }

    func testWorkTitlesSayWhatTheyHide() {
        XCTAssertEqual(WidgetLoader.workTitle(.pr), "PR Azure DevOps")
        XCTAssertEqual(WidgetLoader.workTitle(.build), "Pipeline Azure DevOps")
        XCTAssertEqual(WidgetLoader.workTitle(.issue), "Ticket Azure DevOps")
        XCTAssertEqual(WidgetLoader.workTitle(.handoff), "Élément Azure DevOps")
    }
}
