import AppKit
import HubAPI
import HubCore
import HubDesign
import HubDesignGallery
import SwiftUI
import XCTest

@testable import Lineup

/// The Sport screens on the Mac (A13), on the fixtures moved to now, loaded before rendering.
@MainActor
final class SportSnapshots: XCTestCase {
    private func loadedModel(_ options: MockOptions = MockOptions(clock: .live)) async -> AppModel {
        let model = AppModel.preview(options)
        await model.guides.refresh()
        if let id = model.guides.workouts?.first?.id { await model.guides.load(guide: id) }
        await model.logs.refresh(week: HubClock.today(in: .current))
        await model.logs.refreshRecent()
        return model
    }

    /// The off-screen window turns the run loop, but a view's own task gets no time to load and
    /// decode a picture there: the programme's pictures go into the image cache first, and the
    /// pictures then show from it as they do on a device once loaded.
    private func preloadPictures(_ model: AppModel, guide: Guide) async {
        let images = model.images
        let loader = HubImageLoader { name in try await images.data(for: name, kind: .guide) }
        for name in guide.sessions.flatMap(\.circuits).flatMap(\.exercises).compactMap(\.imageName) {
            let cached = await HubImage.preload(name, using: loader)
            XCTAssertTrue(cached, "\(name) did not load")
        }
    }

    func testSportScreens() async throws {
        let model = await loadedModel()
        let today = HubClock.today(in: .current)
        let programme = try XCTUnwrap(model.guides.workouts?.first?.id)
        await preloadPictures(model, guide: try XCTUnwrap(model.guides.guide(programme)))
        let log = try XCTUnwrap(model.logs.logs(inWeekOf: today)?.first ?? model.logs.allLogs.first)

        try snapshotScreen(.sport(.home), named: "home", model: model)
        try snapshotScreen(.sport(.programme(guideID: programme)), named: "programme", model: model)
        // The exercise sheet is the programme's inspector on the Mac (DESIGN §19.2 rule 8).
        try snapshotSport(ProgrammeView(guideID: programme, exercise: (0, ExerciseRef(circuit: 1, exercise: 2))), named: "exercise", model: model)
        try snapshotScreen(.sport(.history(day: nil, week: true)), named: "history", model: model)
        try snapshotScreen(.sport(.history(day: log.day, week: false)), named: "history-day", model: model)
        try snapshotScreen(.sport(.newLog(guideID: programme)), named: "log-new", model: model)
        try snapshotScreen(.sport(.editLog(id: log.id)), named: "log-edit", model: model)
    }

    /// A Sport view outside a route, with what `SportRootView` gives its screens.
    private func snapshotSport(_ view: some View, named name: String, model: AppModel) throws {
        let images = model.images
        let hosted = NavigationStack { view }
            .environment(\.hubImageLoader, HubImageLoader { name in try await images.data(for: name, kind: .guide) })
            .tint(Color.hub.tint)
            .lineupEnvironment(model)
        for scheme in [ColorScheme.light, .dark] {
            let data = try MacSnapshot.png(of: hosted, colorScheme: scheme)
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = "\(name)-mac-\(scheme == .dark ? "dark" : "light").png"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    /// A sheet at the size the Mac gives it, rather than the whole window.
    private func snapshotSheet(_ view: some View, named name: String, size: CGSize, model: AppModel) throws {
        let hosted = view.lineupEnvironment(model)
        for scheme in [ColorScheme.light, .dark] {
            let data = try MacSnapshot.png(of: hosted, size: size, colorScheme: scheme)
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = "\(name)-mac-\(scheme == .dark ? "dark" : "light").png"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testSportSheetsAndStates() async throws {
        let model = await loadedModel()
        let today = HubClock.today(in: .current)
        let programme = try XCTUnwrap(model.guides.workouts?.first?.id)
        let guide = try XCTUnwrap(model.guides.guide(programme))
        await preloadPictures(model, guide: guide)
        let sheet = CGSize(width: SportMetrics.formSheetIdealWidth, height: 680)

        // `hub://` deep links still open the exercise as the router's sheet.
        try snapshotSheet(
            NavigationStack { RouteView(route: .sport(.exercise(guideID: programme, session: 0, exercise: ExerciseRef(circuit: 1, exercise: 2)))) },
            named: "exercise-sheet", size: sheet, model: model)

        let log = try XCTUnwrap(model.logs.logs(inWeekOf: today)?.first { !$0.circuits.isEmpty })
        let edit = LogFormModel(mode: .edit(logID: log.id))
        await edit.prepare(guides: model.guides, logs: model.logs)
        edit.fieldErrors = ["local_time": "L'heure ne peut pas être après maintenant."]
        try snapshotSheet(NavigationStack { LogFormView(model: edit) }, named: "log-edit-error", size: sheet, model: model)

        let circuit = try XCTUnwrap(edit.form.draft.circuits.first)
        let effort = EffortTarget(circuit: 0, exercise: 0, round: 1, name: circuit.exercises.first?.name ?? "")
        try snapshotSheet(
            LogEffortEditor(target: effort, initial: Effort(round: 1, rpe: 7, note: "Ça tire")) { _, _ in },
            named: "log-effort", size: SportMetrics.effortSheetMin, model: model)
        try snapshotSheet(
            LogEffortEditor(target: effort, initial: nil) { _, _ in },
            named: "log-effort-unrated", size: SportMetrics.effortSheetMin, model: model)

        let now = HubClock.now
        await model.guides.saveRunForScreenshots(
            RunState(session: 0, index: 4, done: [0, 1, 2], startedAt: now.addingTimeInterval(-1200), updated: now.addingTimeInterval(-720)),
            for: programme)
        try snapshotScreen(.sport(.programme(guideID: programme)), named: "programme-resume", model: model)

        let offline = await loadedModel(MockOptions(clock: .live, failures: [MockFailure("POST /guides/*/logs", .offline)]))
        let offlineGuide = try XCTUnwrap(offline.guides.guide(programme))
        let queued = LogForm.adding(offlineGuide.sessions[1], day: today, time: LocalTime(HubClock.now)).logIn(source: .later)
        _ = await offline.logs.add(queued, guideID: programme, guideTitle: offlineGuide.title)
        try snapshotScreen(.sport(.history(day: nil, week: true)), named: "history-queued", model: offline)

        let failing = await loadedModel(MockOptions(scenario: .failing, clock: .live))
        try snapshotScreen(.sport(.home), named: "home-error", model: failing)
    }

    /// The new-log form going from Séance A to the smaller Séance B and back, in one live view:
    /// rows of the bigger plan read once more after the switch and must not trap.
    func testSwitchingSessionsInTheFormKeepsItAlive() async throws {
        let model = await loadedModel()
        let programme = try XCTUnwrap(model.guides.workouts?.first?.id)
        let form = LogFormModel(mode: .new(guideID: programme))
        await form.prepare(guides: model.guides, logs: model.logs)
        XCTAssertGreaterThan(form.sessions.count, 1)
        form.choose(session: 0)

        let host = NSHostingView(rootView: NavigationStack { LogFormView(model: form) }.lineupEnvironment(model))
        let window = NSWindow(contentRect: CGRect(x: -6000, y: -6000, width: 560, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        let settle = {
            for _ in 0..<6 {
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
        }
        settle()
        for index in [1, 0, 1, 0] {
            form.choose(session: index)
            settle()
            XCTAssertEqual(form.form.draft.session, form.sessions[index].name)
        }
    }

    func testSportStates() async throws {
        let empty = await loadedModel(MockOptions(scenario: .empty, clock: .live))
        try snapshotScreen(.sport(.home), named: "home-empty", model: empty)
        try snapshotScreen(.sport(.history(day: nil, week: true)), named: "history-empty", model: empty)
        let offline = await loadedModel(MockOptions(scenario: .offline, clock: .live))
        try snapshotScreen(.sport(.home), named: "home-offline", model: offline)
        try snapshotScreen(.sport(.history(day: nil, week: true)), named: "history-offline", model: offline)
    }
}

/// The log store on the mock: optimistic writes, the outbox when offline, delete with undo.
@MainActor
final class SportStoreTests: XCTestCase {
    func testAddEditDeleteALog() async throws {
        let model = AppModel.preview(MockOptions(clock: .live))
        let logs = model.logs
        await model.guides.refresh()
        let programme = try XCTUnwrap(model.guides.workouts?.first?.id)
        await model.guides.load(guide: programme)
        let guide = try XCTUnwrap(model.guides.guide(programme))
        let today = HubClock.today(in: .current)
        await logs.refresh(week: today)
        let before = logs.logs(inWeekOf: today)?.count ?? 0

        var form = LogForm.adding(guide.sessions[1], day: today, time: LocalTime(hour: 7, minute: 0))
        form.minutes = 35
        form.draft.circuits[0].tapRound(form.draft.circuits[0].roundsPlanned)
        form.draft.circuits[0].exercises[0].setEffort(round: 1, rpe: 8, note: "Ça tire")
        let input = form.logIn(source: .later)
        XCTAssertFalse(input.completed)
        XCTAssertEqual(input.localDay, today.description)
        XCTAssertEqual(input.localTime, "07:00")
        XCTAssertEqual(input.durationSeconds, 2100)

        guard case .saved(let saved) = await logs.add(input, guideID: programme, guideTitle: guide.title) else {
            return XCTFail("the log was not saved")
        }
        XCTAssertEqual(saved.source, .later)
        XCTAssertEqual(logs.logs(inWeekOf: today)?.count, before + 1)
        // The day may already hold a seeded session at another time: the new one is among them.
        XCTAssertTrue(logs.logs(on: today)?.contains { $0.id == saved.id } == true)

        var edited = saved.form
        edited.notes = "Bonne séance"
        edited.feeling = .good
        guard case .saved(let updated) = await logs.update(saved, with: edited.logIn(source: saved.source)) else {
            return XCTFail("the edit was not saved")
        }
        XCTAssertEqual(updated.notes, "Bonne séance")
        XCTAssertEqual(logs.log(id: saved.id)?.feeling, Feeling.good.rawValue)

        logs.hide(saved.id)
        XCTAssertNil(logs.logs(inWeekOf: today)?.first { $0.id == saved.id })
        logs.restore(saved.id)
        XCTAssertNotNil(logs.log(id: saved.id))
        logs.hide(saved.id)
        let error = await logs.delete(updated)
        XCTAssertNil(error)
        XCTAssertEqual(logs.logs(inWeekOf: today)?.count, before)
    }

    /// A programme reached by a deep link: its "Dernières séances" come from `GET /guides/{id}`
    /// only, no week of logs is loaded, and editing or deleting one still reaches the server.
    func testEditAndDeleteALogKnownOnlyFromItsProgramme() async throws {
        let model = AppModel.preview(MockOptions(clock: .live))
        let logs = model.logs
        await model.guides.refresh()
        let programme = try XCTUnwrap(model.guides.workouts?.first?.id)
        await model.guides.load(guide: programme)
        let old = try XCTUnwrap(model.guides.recentLogs(programme).last)
        XCTAssertNil(logs.log(id: old.id), "no loaded week holds it")

        let form = LogFormModel(mode: .edit(logID: old.id))
        await form.prepare(guides: model.guides, logs: logs)
        XCTAssertEqual(form.phase, .ready)
        form.form.notes = "Retouchée"
        guard case .saved(let updated) = await form.save(logs: logs) else {
            return XCTFail("the edit of a log outside the loaded weeks was not sent")
        }
        XCTAssertEqual(updated.id, old.id)
        XCTAssertEqual(updated.notes, "Retouchée")

        logs.hide(old.id)
        let error = await logs.delete(updated)
        XCTAssertNil(error, "the DELETE was not sent")
        XCTAssertTrue(logs.isDeleted(old.id))
        XCTAssertFalse(logs.visible(model.guides.recentLogs(programme)).contains { $0.id == old.id },
                       "the deleted log came back in the programme's latest sessions")
        guard case .failure(.notFound) = await logs.detail(old.id) else {
            return XCTFail("the server still has the log")
        }
    }

    /// A log created offline has no server id yet: it cannot be edited or deleted until sent.
    func testALogWaitingToBeCreatedIsNotEditedOrDeleted() async throws {
        let model = AppModel.preview(MockOptions(clock: .live, failures: [MockFailure("POST /guides/*/logs", .offline)]))
        let logs = model.logs
        await model.guides.refresh()
        let programme = try XCTUnwrap(model.guides.workouts?.first?.id)
        await model.guides.load(guide: programme)
        let guide = try XCTUnwrap(model.guides.guide(programme))
        let input = LogForm.adding(guide.sessions[0], day: HubClock.today(in: .current), time: LocalTime(hour: 6, minute: 0)).logIn(source: .later)
        guard case .queued(let local) = await logs.add(input, guideID: programme, guideTitle: guide.title) else {
            return XCTFail("the log was not queued")
        }
        XCTAssertTrue(logs.isWaitingToBeCreated(local.id))
        let pending = await model.repository.stores.outbox.pending.count

        guard case .failed = await logs.update(local, with: input) else { return XCTFail("a queued creation was edited") }
        let refused = await logs.delete(local)
        XCTAssertNotNil(refused)
        let after = await model.repository.stores.outbox.pending.count
        XCTAssertEqual(after, pending, "a second write was queued for a local id")
        XCTAssertNotNil(logs.log(id: local.id), "the queued log left the screen")

        let form = LogFormModel(mode: .edit(logID: local.id))
        await form.prepare(guides: model.guides, logs: logs)
        XCTAssertEqual(form.phase, .waitingToBeSent)
    }

    func testFieldErrorsLandUnderTheirField() {
        XCTAssertEqual(LogFormModel.anchor(of: "notes"), .notes)
        XCTAssertEqual(LogFormModel.anchor(of: "local_time"), .time)
        XCTAssertEqual(LogFormModel.anchor(of: "local_day"), .day)
        XCTAssertEqual(LogFormModel.anchor(of: "duration_seconds"), .duration)
        XCTAssertEqual(LogFormModel.anchor(of: "circuits[1].exercises[0].reps"), .circuit(1))
        XCTAssertEqual(LogFormModel.anchor(of: "circuits.2"), .circuit(2))
        XCTAssertEqual(LogFormModel.anchor(of: "completed"), .what)
    }

    /// The saved run shows only while it is under six hours old.
    func testASavedRunExpiresAtUse() async throws {
        let model = AppModel.preview(MockOptions(clock: .live))
        await model.guides.refresh()
        let programme = try XCTUnwrap(model.guides.workouts?.first?.id)
        await model.guides.load(guide: programme)
        let now = HubClock.now
        await model.guides.saveRunForScreenshots(RunState(session: 0, index: 2, startedAt: now.addingTimeInterval(-600), updated: now.addingTimeInterval(-300)), for: programme)
        XCTAssertNotNil(model.guides.savedRun(programme))
        XCTAssertNil(model.guides.savedRun(programme, at: now.addingTimeInterval(RunState.lifetime)))
    }

    func testAnOfflineLogWaitsInTheOutbox() async throws {
        let model = AppModel.preview(MockOptions(clock: .live, failures: [MockFailure("POST /guides/*/logs", .offline)]))
        let logs = model.logs
        await model.guides.refresh()
        let programme = try XCTUnwrap(model.guides.workouts?.first?.id)
        await model.guides.load(guide: programme)
        let guide = try XCTUnwrap(model.guides.guide(programme))
        let today = HubClock.today(in: .current)
        await logs.refresh(week: today)

        let input = LogForm.adding(guide.sessions[0], day: today, time: LocalTime(hour: 6, minute: 30)).logIn(source: .later)
        guard case .queued(let local) = await logs.add(input, guideID: programme, guideTitle: guide.title) else {
            return XCTFail("the log was not queued")
        }
        XCTAssertTrue(logs.isQueued(local.id))
        XCTAssertEqual(logs.pendingCount, 1)
        XCTAssertNotNil(logs.logs(on: today)?.first { $0.id == local.id })
    }

    /// Once the outbox sends a queued creation, the log leaves "en attente" and takes its server id.
    func testAQueuedLogIsSentWhenTheOutboxFlushes() async throws {
        let model = AppModel.preview(MockOptions(clock: .live, failures: [MockFailure("POST /guides/*/logs", .offline)]))
        let logs = model.logs
        await model.guides.refresh()
        let programme = try XCTUnwrap(model.guides.workouts?.first?.id)
        await model.guides.load(guide: programme)
        let guide = try XCTUnwrap(model.guides.guide(programme))
        let today = HubClock.today(in: .current)
        await logs.refresh(week: today)
        let input = LogForm.adding(guide.sessions[0], day: today, time: LocalTime(hour: 6, minute: 45)).logIn(source: .later)
        guard case .queued(let local) = await logs.add(input, guideID: programme, guideTitle: guide.title) else {
            return XCTFail("the log was not queued")
        }
        XCTAssertEqual(logs.pendingCount, 1)

        await (model.repository.client as? MockHubClient)?.clearFailures()
        await logs.syncWithOutbox()
        XCTAssertEqual(logs.pendingCount, 0)
        XCTAssertFalse(logs.isQueued(local.id))
        XCTAssertNil(logs.log(id: local.id), "the local copy stayed beside the sent log")
        XCTAssertNotNil(logs.logs(on: today)?.first { $0.localTime == "06:45" && !$0.id.hasPrefix("local-") })
    }

    /// Switching sessions takes the new session's duration unless one was typed, and a date
    /// changed before the switch still asks before closing.
    func testSwitchingSessionsKeepsOnlyWhatWasTyped() async throws {
        let model = AppModel.preview(MockOptions(clock: .live))
        await model.guides.refresh()
        let programme = try XCTUnwrap(model.guides.workouts?.first?.id)
        let form = LogFormModel(mode: .new(guideID: programme))
        await form.prepare(guides: model.guides, logs: model.logs)
        XCTAssertGreaterThan(form.sessions.count, 1)
        let estimate = { (index: Int) in max(1, Int((Double(form.sessions[index].estimatedSeconds) / 60).rounded())) }

        form.choose(session: 0)
        XCTAssertEqual(form.form.minutes, estimate(0))
        form.choose(session: 1)
        XCTAssertEqual(form.form.minutes, estimate(1))
        XCTAssertFalse(form.isDirty)

        let yesterday = HubClock.today(in: .current).adding(days: -1)
        form.form.day = yesterday
        form.form.minutes = 42
        form.choose(session: 0)
        XCTAssertEqual(form.form.day, yesterday)
        XCTAssertEqual(form.form.minutes, 42)
        XCTAssertTrue(form.isDirty)
    }

    func testAFailedEditPutsTheLogBack() async throws {
        let model = AppModel.preview(MockOptions(clock: .live, failures: [MockFailure("PUT /logs/*", .invalid(field: "notes", detail: "trop long"))]))
        let logs = model.logs
        let today = HubClock.today(in: .current)
        await logs.refresh(week: today)
        let log = try XCTUnwrap(logs.logs(inWeekOf: today)?.first)
        var form = log.form
        form.notes = "changé"
        guard case .failed(.invalid(let field, _)) = await logs.update(log, with: form.logIn(source: log.source)) else {
            return XCTFail("the edit did not fail")
        }
        XCTAssertEqual(field, "notes")
        XCTAssertEqual(logs.log(id: log.id)?.notes, log.notes)
    }

    func testFromStoredLogsToTheForm() {
        let stored = LogCircuit(
            name: "Force", roundsDone: nil, roundsPlanned: 4,
            exercises: [LogExercise(name: "Dips", reps: "12", load: "", done: true, efforts: [LogEffort(round: nil, rpe: 7), LogEffort(round: 2, rpe: 6)])])
        let circuit = LoggedCircuit(stored)
        XCTAssertEqual(SportCopy.roundsFraction(circuit), "?/4 tours")
        XCTAssertEqual(circuit.exercises[0].efforts, [Effort(round: 2, rpe: 6)])
        let back = LogCircuit(circuit.known)
        XCTAssertEqual(back.roundsDone, 0)
        XCTAssertEqual(back.exercises[0].efforts, [LogEffort(round: 2, rpe: 6)])
        XCTAssertEqual(SportCopy.roundsFraction(LoggedCircuit(name: "", roundsPlanned: 1, roundsDone: 1, exercises: [])), "1/1 tour")
    }
}
