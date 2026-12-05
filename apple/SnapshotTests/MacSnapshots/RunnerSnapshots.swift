import HubCore
import HubDesign
import HubDesignGallery
import HubStore
import SwiftUI
import XCTest

@testable import Lineup

/// The runner and its Bilan on the Mac, at the window's 1280 × 800 pt (A14).
@MainActor
final class RunnerSnapshots: XCTestCase {
    private let guideID = "programme-haut-du-corps"

    func testRunnerRest() async throws {
        let model = AppModel.preview()
        await RunnerDemo.prepare(model: model, guideID: guideID, step: 6, paused: true)
        try snapshotScreen(.runner(.workout(guideID: guideID, session: 0)), named: "runner-rest", model: model)
    }

    func testRunnerReps() async throws {
        let model = AppModel.preview()
        await RunnerDemo.prepare(model: model, guideID: guideID, step: 13)
        model.workout.dismissPrompt()
        try snapshotScreen(.runner(.workout(guideID: guideID, session: 0)), named: "runner-reps", model: model)
    }

    func testRunnerTimed() async throws {
        let model = AppModel.preview()
        await RunnerDemo.prepare(model: model, guideID: guideID, step: 9, paused: true)
        model.workout.dismissPrompt()
        try snapshotScreen(.runner(.workout(guideID: guideID, session: 0)), named: "runner-timed", model: model)
    }

    func testBilan() async throws {
        let model = AppModel.preview()
        await RunnerDemo.prepare(model: model, guideID: guideID, step: .max, finish: .completed)
        try snapshotScreen(.runner(.bilan(guideID: guideID, session: 0)), named: "bilan", model: model)
    }

    func testBilanStopped() async throws {
        let model = AppModel.preview()
        await RunnerDemo.prepare(model: model, guideID: guideID, step: 8, finish: .stopped)
        try snapshotScreen(.runner(.bilan(guideID: guideID, session: 0)), named: "bilan-stopped", model: model)
    }

    // MARK: The runner window of DESIGN §3.3 (480 × 720), running, and at a large text size

    func testRunnerWindowSize() async throws {
        let model = AppModel.preview()
        await RunnerDemo.prepare(model: model, guideID: guideID, step: 6)
        try snapshot(named: "runner-rest-window", model: model, size: CGSize(width: 480, height: 720))
        let reps = AppModel.preview()
        await RunnerDemo.prepare(model: reps, guideID: guideID, step: 13)
        reps.workout.dismissPrompt()
        try snapshot(named: "runner-reps-window", model: reps, size: CGSize(width: 480, height: 720))
    }

    func testRunnerRunningRest() async throws {
        let model = AppModel.preview()
        await RunnerDemo.prepare(model: model, guideID: guideID, step: 6)
        try snapshot(named: "runner-rest-running", model: model, size: CGSize(width: 1280, height: 800))
    }

    func testRunnerLargeText() async throws {
        let model = AppModel.preview()
        await RunnerDemo.prepare(model: model, guideID: guideID, step: 6, paused: true)
        try snapshot(named: "runner-rest-window-ax", model: model, size: CGSize(width: 480, height: 720), typeSize: .accessibility3)
        let bilan = AppModel.preview()
        await RunnerDemo.prepare(model: bilan, guideID: guideID, step: .max, finish: .completed)
        try snapshot(named: "bilan-ax", model: bilan, route: .runner(.bilan(guideID: guideID, session: 0)), size: CGSize(width: 1280, height: 800), typeSize: .accessibility3)
    }

    func testRunnerStatusViews() throws {
        for (name, state) in [("loading", RunnerStatusView.State.loading), ("error", .failed(.offline)), ("empty", .noProgramme), ("nothing", .nothingToRate)] {
            let view = NavigationStack { RunnerStatusView(state: state, close: {}, retry: {}) }
                .lineupEnvironment(.preview())
                .environment(\.colorScheme, .dark)
            let data = try MacSnapshot.png(of: view, size: CGSize(width: 480, height: 720), colorScheme: .dark)
            attach(data, named: "runner-status-\(name)-mac-dark.png")
        }
    }

    /// The runner is always dark, so one picture per state; a longer settle lets the exercise
    /// image load.
    private func snapshot(
        named name: String,
        model: AppModel,
        route: Route? = nil,
        size: CGSize,
        typeSize: DynamicTypeSize = .large
    ) throws {
        let view = NavigationStack { RouteView(route: route ?? .runner(.workout(guideID: guideID, session: 0))) }
            .lineupEnvironment(model)
            .environment(\.dynamicTypeSize, typeSize)
        let data = try MacSnapshot.png(of: view, size: size, colorScheme: .dark, settle: 3)
        attach(data, named: "\(name)-mac-dark.png")
    }

    private func attach(_ data: Data, named name: String) {
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// The engine's transitions, with nothing moving by itself.
@MainActor
final class WorkoutEngineTests: XCTestCase {
    private func engine(at date: Date = Date(timeIntervalSince1970: 1_000_000)) -> (WorkoutEngine, Guide) {
        let engine = WorkoutEngine(local: LocalState(location: .temporary()))
        engine.autoTicks = false
        engine.now = { date }
        let session = WorkoutSession(name: "Séance A", circuits: [
            Circuit(name: "C1", rounds: 2, restBetweenExercises: 20, restBetweenRounds: 60, exercises: [
                Exercise(name: "Pompes", reps: "12"),
                Exercise(name: "Gainage", duration: 30),
            ]),
        ])
        return (engine, Guide(id: "g", kind: .workout, title: "Prog", sessions: [session]))
    }

    func testStartsOnPrepareWithACountdown() {
        let (engine, guide) = engine()
        engine.start(guide: guide, session: 0)
        XCTAssertEqual(engine.step?.kind, .prepare)
        XCTAssertEqual(engine.remaining(at: engine.now()), 10)
        XCTAssertFalse(engine.isPaused)
    }

    func testRepsStepHasNoCountdownAndNextMarksDoneWithAPromptForTheRest() {
        let (engine, guide) = engine()
        engine.start(guide: guide, session: 0)
        engine.next()
        XCTAssertEqual(engine.step?.kind, .work)
        XCTAssertNil(engine.live?.stepEndsAt)
        engine.next()
        XCTAssertEqual(engine.live?.run.done, [1])
        XCTAssertEqual(engine.step?.kind, .rest)
        XCTAssertEqual(engine.prompt?.step, 1)
        XCTAssertNil(engine.prompt?.leavesAt, "the bar stays for the whole rest")
        engine.next()
        XCTAssertNil(engine.prompt, "the next work step takes the bar away")
    }

    func testSkipDoesNotMarkDone() {
        let (engine, guide) = engine()
        engine.start(guide: guide, session: 0)
        engine.next()
        engine.skip()
        XCTAssertEqual(engine.live?.run.done, [])
        XCTAssertNil(engine.prompt)
    }

    func testPauseKeepsTheTimeLeftAndResumeRecomputesTheEnd() {
        var date = Date(timeIntervalSince1970: 1_000_000)
        let (engine, guide) = engine()
        engine.now = { date }
        engine.start(guide: guide, session: 0)
        date += 4
        engine.pause()
        XCTAssertTrue(engine.isPaused)
        XCTAssertEqual(engine.remaining(at: date + 100) ?? 0, 6, accuracy: 0.001)
        date += 50
        engine.resume()
        XCTAssertEqual(engine.live?.stepEndsAt, date + 6)
    }

    func testTickAdvancesAndCatchesUpAfterTheBackground() {
        var date = Date(timeIntervalSince1970: 1_000_000)
        let (engine, guide) = engine()
        engine.now = { date }
        engine.start(guide: guide, session: 0)
        date += 10.5
        engine.tick()
        XCTAssertEqual(engine.live?.run.index, 1, "prepare ran out")
        engine.next()
        engine.next()
        date += 20 + 30 + 5
        engine.tick()
        XCTAssertEqual(engine.live?.run.index, 4, "the rest and the timed work ended while away")
        XCTAssertEqual(engine.live?.run.done, [1, 3])
    }

    func testNoRestAfterAWorkStepKeepsTheBarEightSeconds() {
        var date = Date(timeIntervalSince1970: 1_000_000)
        let session = WorkoutSession(name: "S", circuits: [
            Circuit(name: "C", rounds: 1, exercises: [Exercise(name: "A", reps: "5"), Exercise(name: "B", reps: "5")]),
        ])
        let guide = Guide(id: "g2", kind: .workout, title: "P", sessions: [session])
        let engine = WorkoutEngine(local: LocalState(location: .temporary()))
        engine.autoTicks = false
        engine.now = { date }
        engine.start(guide: guide, session: 0)
        engine.next()
        engine.next()
        XCTAssertEqual(engine.prompt?.leavesAt, date + 8)
        date += 8.1
        engine.tick()
        XCTAssertNil(engine.prompt)
    }

    func testRatingAndCompletingGoesToTheBilan() {
        let (engine, guide) = engine()
        engine.start(guide: guide, session: 0)
        engine.next()
        engine.next()
        engine.ratePrompt(rpe: 7, note: "Ça tire")
        XCTAssertEqual(engine.effort(ExerciseRef(circuit: 0, exercise: 0), round: 1), Effort(round: 1, rpe: 7, note: "Ça tire"))
        while engine.live != nil { engine.next() }
        XCTAssertEqual(engine.finished?.outcome, .completed)
        XCTAssertEqual(engine.finished?.run.done.count, 4)
        engine.discard()
        XCTAssertNil(engine.finished)
    }

    func testFinishStopsEarly() {
        let (engine, guide) = engine()
        engine.start(guide: guide, session: 0)
        engine.next()
        engine.finish()
        XCTAssertEqual(engine.finished?.outcome, .stopped)
        XCTAssertFalse(engine.isRunning)
    }

    func testAddRestOnlyDuringARest() {
        let (engine, guide) = engine()
        engine.start(guide: guide, session: 0)
        engine.addRest()
        XCTAssertEqual(engine.remaining(at: engine.now()), 10, "prepare is not a rest")
        engine.next()
        engine.next()
        engine.addRest()
        XCTAssertEqual(engine.remaining(at: engine.now()), 50)
        XCTAssertEqual(engine.stepLength, 50)
    }

    func testOpenResumesTheSavedRunPaused() async throws {
        let location = StorageLocation.temporary()
        let local = LocalState(location: location)
        let date = Date()
        let (seed, guide) = engine(at: date)
        _ = seed
        try await local.saveRun(RunState(session: 0, index: 4, done: [1, 3], startedAt: date - 600, updated: date - 60), for: guide.id)
        let engine = WorkoutEngine(local: local)
        engine.autoTicks = false
        await engine.open(guide: guide, session: 0)
        XCTAssertEqual(engine.live?.run.index, 4)
        XCTAssertEqual(engine.live?.run.done, [1, 3])
        XCTAssertTrue(engine.isPaused)
    }

    func testAPausedPromptDrainsAgainOnTheNextStep() {
        var date = Date(timeIntervalSince1970: 1_000_000)
        let session = WorkoutSession(name: "S", circuits: [
            Circuit(name: "C", rounds: 1, exercises: [Exercise(name: "A", reps: "5"), Exercise(name: "B", duration: 30), Exercise(name: "C", reps: "5")]),
        ])
        let guide = Guide(id: "g3", kind: .workout, title: "P", sessions: [session])
        let engine = WorkoutEngine(local: LocalState(location: .temporary()))
        engine.autoTicks = false
        engine.now = { date }
        engine.start(guide: guide, session: 0)
        engine.next()
        engine.next()
        XCTAssertEqual(engine.prompt?.leavesAt, date + 8, "no rest after A: the bar stays 8 s over B")
        date += 3
        engine.pause()
        XCTAssertEqual(engine.prompt?.pausedLeft ?? 0, 5, accuracy: 0.001)
        engine.skip()
        XCTAssertNil(engine.prompt?.pausedLeft)
        XCTAssertEqual(engine.prompt?.leavesAt, date + 5)
        date += 5.1
        engine.tick()
        XCTAssertNil(engine.prompt)
    }

    func testRatingInTheBilanKeepsTheEndOfTheRun() {
        var date = Date(timeIntervalSince1970: 1_000_000)
        let (engine, guide) = engine()
        engine.now = { date }
        engine.start(guide: guide, session: 0)
        engine.next()
        engine.next()
        engine.finish()
        let end = try! XCTUnwrap(engine.finished?.finishedAt)
        date += 600
        engine.rate(ExerciseRef(circuit: 0, exercise: 0), round: 1, rpe: 5, note: "")
        XCTAssertEqual(engine.finished?.run.updated, end)
    }

    func testOpeningAnotherSessionKeepsTheLiveRun() async {
        let (engine, guide) = engine()
        engine.start(guide: guide, session: 0)
        engine.next()
        let other = Guide(id: "other", kind: .workout, title: "Autre", sessions: guide.sessions)
        await engine.open(guide: other, session: 0)
        XCTAssertEqual(engine.live?.guide.id, "g")
        XCTAssertEqual(engine.live?.run.index, 1)
    }

    func testTenSecondsLeftIsMarkedOnce() {
        var date = Date(timeIntervalSince1970: 1_000_000)
        let (engine, guide) = engine()
        engine.now = { date }
        engine.start(guide: guide, session: 0)
        engine.next()
        engine.next()
        XCTAssertEqual(engine.step?.kind, .rest)
        date += 10
        engine.tick()
        XCTAssertEqual(engine.tenSecondsLeft, 1)
        date += 1
        engine.tick()
        XCTAssertEqual(engine.tenSecondsLeft, 1)
    }

    func testBackgroundPhasesRunToTheNextRepsStepOrTheEnd() {
        let date = Date(timeIntervalSince1970: 1_000_000)
        let (engine, guide) = engine(at: date)
        engine.start(guide: guide, session: 0)
        XCTAssertEqual(engine.upcomingPhases().map(\.at), [date + 10], "prepare, then a reps step that waits for a tap")
        engine.next()
        XCTAssertEqual(engine.upcomingPhases(), [], "a reps step has no end")
        engine.next()
        let phases = engine.upcomingPhases()
        XCTAssertEqual(phases.map(\.at), [date + 20, date + 50, date + 110])
        XCTAssertEqual(phases.map(\.title), [Timeline.Step.Kind.work.label, Timeline.Step.Kind.roundRest.label, Timeline.Step.Kind.work.label])
        engine.pause()
        XCTAssertEqual(engine.upcomingPhases(), [], "nothing fires while paused")
        engine.resume()
        engine.jump(to: 7)
        XCTAssertEqual(engine.upcomingPhases().map(\.title), [RunnerCopy.string("runner.speech.complete")])
        engine.finish()
        XCTAssertEqual(engine.upcomingPhases(), [])
    }

    func testStoppedBilanUnticksExercisesNeverDone() {
        let (engine, guide) = engine()
        engine.start(guide: guide, session: 0)
        engine.next()
        engine.next()
        engine.ratePrompt(rpe: 6)
        engine.finish()
        let model = BilanModel(finished: try! XCTUnwrap(engine.finished))
        XCTAssertEqual(model.draft.circuits[0].roundsDone, 0)
        XCTAssertTrue(model.draft.circuits[0].exercises[0].done)
        XCTAssertFalse(model.draft.circuits[0].exercises[1].done)
        XCTAssertTrue(model.hasUncountedRatings(circuit: 0))
    }

    func testBilanModelBuildsTheLogFromTheRun() {
        let (engine, guide) = engine()
        engine.start(guide: guide, session: 0)
        engine.next()
        engine.next()
        engine.ratePrompt(rpe: 6)
        while engine.live != nil { engine.next() }
        let model = BilanModel(finished: try! XCTUnwrap(engine.finished))
        XCTAssertEqual(model.draft.circuits[0].roundsDone, 2)
        XCTAssertEqual(model.pending.count, 3, "four rounds done, one rated")
        model.feeling = .good
        model.draft.circuits[0].roundsDone = 1
        let log = model.logIn(timeZone: TimeZone(identifier: "Europe/Paris")!)
        XCTAssertEqual(log.source, .timer)
        XCTAssertFalse(log.completed)
        XCTAssertEqual(log.feeling, 4)
        XCTAssertEqual(log.circuits[0].exercises[0].efforts.map(\.rpe), [6])
        XCTAssertEqual(log.tz, "Europe/Paris")
    }
}
