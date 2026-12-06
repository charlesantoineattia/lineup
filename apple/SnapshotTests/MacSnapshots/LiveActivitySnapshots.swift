import HubCore
import HubDesign
import HubDesignGallery
import HubFixtures
import HubIntents
import SwiftUI
import XCTest

@testable import Lineup

/// The Live Activities (DESIGN §11.2): what the engines' state maps to, and the Lock Screen and
/// Dynamic Island views drawn on boards at the system's sizes. macOS has no Live Activities and
/// the simulator cannot be locked from the command line, so these boards are how the views are
/// looked at off a device.
@MainActor
final class LiveActivitySnapshots: XCTestCase {
    private let now = Date.now

    // MARK: Content

    func testWorkStepMapsPhaseRoundAndNext() throws {
        let sample = try XCTUnwrap(LiveActivityDemo.workout("work", now: now))
        let state = sample.state
        XCTAssertEqual(sample.attributes.sessionName, "Séance A")
        XCTAssertEqual(sample.attributes.url?.absoluteString, "hub://workout/programme-haut-du-corps/0")
        XCTAssertEqual(state.phase, .work)
        XCTAssertEqual(state.exercise, "Gainage")
        XCTAssertEqual(state.amount, Formatters.duration(40))
        XCTAssertFalse(state.isUpcoming)
        XCTAssertEqual(state.round, 2)
        XCTAssertEqual(state.rounds, 3)
        XCTAssertEqual(state.position, 9)
        XCTAssertEqual(state.positions, 14)
        XCTAssertEqual(state.next, "Développé épaules")
        let countdown = try XCTUnwrap(state.countdown)
        XCTAssertEqual(countdown.upperBound.timeIntervalSince(countdown.lowerBound), 40, accuracy: 0.001)
        XCTAssertEqual(LiveActivityContent.staleDate(for: state), countdown.upperBound.addingTimeInterval(LiveActivityContent.staleGrace))
    }

    func testRestShowsTheUpcomingExercise() throws {
        let state = try XCTUnwrap(LiveActivityDemo.workout("rest", now: now)?.state)
        XCTAssertEqual(state.phase, .rest)
        XCTAssertTrue(state.isUpcoming)
        XCTAssertEqual(state.exercise, "Gainage")
        XCTAssertEqual(state.next, "Développé épaules")
        XCTAssertNotNil(state.countdown)
    }

    func testRepsStepHasNoCountdown() throws {
        let state = try XCTUnwrap(LiveActivityDemo.workout("reps", now: now)?.state)
        XCTAssertTrue(state.isReps)
        XCTAssertEqual(state.reps, "12")
        // "12 rép." is the clock: the line under the name keeps only the load (none here).
        XCTAssertEqual(state.amount, "")
        XCTAssertNil(state.countdown)
        XCTAssertNil(LiveActivityContent.staleDate(for: state))
        XCTAssertEqual(state.elapsedFraction(at: now), 1)
    }

    func testPausedStepKeepsWhatIsLeft() throws {
        let state = try XCTUnwrap(LiveActivityDemo.workout("paused", now: now)?.state)
        XCTAssertTrue(state.isPaused)
        XCTAssertNil(state.countdown)
        XCTAssertEqual(state.elapsedFraction(at: now), 18.0 / 40.0, accuracy: 0.001)
    }

    func testFinishedRunCountsItsMinutesAndHasNoNext() throws {
        let state = try XCTUnwrap(LiveActivityDemo.workout("finished", now: now)?.state)
        XCTAssertEqual(state.finishedMinutes, 42)
        XCTAssertNil(state.next)
        XCTAssertNil(state.countdown)
    }

    func testTimersPutRingingFirstThenSoonestThenPaused() throws {
        let state = try XCTUnwrap(LiveActivityDemo.timers("timers", now: now))
        XCTAssertEqual(state.timers.map(\.label), ["Parmesan", "Thé", "Cuisson du riz", "Four"])
        XCTAssertEqual(state.more, 1)
        XCTAssertFalse(state.isRinging)

        let ringing = try XCTUnwrap(LiveActivityDemo.timers("timers-ringing", now: now))
        XCTAssertEqual(ringing.lead?.label, "Cuisson des pâtes")
        XCTAssertTrue(ringing.isRinging)
        XCTAssertNil(ringing.lead?.countdown)
        XCTAssertEqual(ringing.more, 0)
    }

    func testNoTimerMeansNoActivity() {
        XCTAssertNil(LiveActivityContent.timers(TimerBoard(), at: now))
    }

    func testStaleTimersActivityReadsAsRinging() throws {
        var board = TimerBoard()
        board.start(key: "free:a", label: "Thé", guide: "", seconds: 60, at: now.addingTimeInterval(-61))
        let state = try XCTUnwrap(LiveActivityContent.timers(board, at: now.addingTimeInterval(-30)))
        XCTAssertFalse(state.shown(isStale: false, at: now).isRinging)
        XCTAssertTrue(state.shown(isStale: true, at: now).isRinging)
        XCTAssertFalse(state.shown(isStale: true, at: now.addingTimeInterval(-40)).isRinging)
    }

    func testDemoNeedsMockMode() {
        XCTAssertNil(LiveActivityDemo.requested(arguments: ["-HubLiveActivityDemo", "work"]))
        XCTAssertNotNil(LiveActivityDemo.requested(arguments: ["-HubMock", "1", "-HubLiveActivityDemo", "work,timers"])?.timers)
    }

    // MARK: Pictures

    /// A secondary check only: macOS draws its own, smaller text styles and buttons, and does not
    /// scale text with the type size. The iOS board (`-HubLiveActivityBoard`) is the reference.
    func testBoards() throws {
        let pages = LiveActivityBoard.Page.allCases
        let now = now
        for (index, chunk) in stride(from: 0, to: pages.count, by: 4).map({ Array(pages[$0..<min($0 + 4, pages.count)]) }).enumerated() {
            let board = HStack(alignment: .top, spacing: 0) {
                ForEach(chunk, id: \.self) { page in
                    LiveActivityBoard(page: page, now: now).frame(width: 402, height: 874)
                }
            }
            for scheme in [ColorScheme.light, .dark] {
                let data = try MacSnapshot.png(of: board, size: CGSize(width: 402 * 4, height: 874), colorScheme: scheme)
                let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
                attachment.name = "liveactivity-board-\(index + 1)-mac-\(scheme == .dark ? "dark" : "light").png"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }
}

/// What the driver asks ActivityKit for, from the engines' state, step by step.
@MainActor
final class LiveActivityPlanTests: XCTestCase {
    private let now = Date.now

    private func live(_ name: String) throws -> WorkoutEngine.Live {
        let sample = try XCTUnwrap(LiveActivityDemo.workout(name, now: now))
        let guide = try XCTUnwrap(try? Fixtures.decode(GuideResponse.self, from: "guide-workout").guide)
        let timeline = guide.sessions[0].timeline
        let index = try XCTUnwrap(timeline.steps.indices.first { i in
            let step = timeline.steps[i]
            return guide.sessions[0].exercise(of: step)?.name == sample.state.exercise && step.kind == sample.state.phase
                && step.round == sample.state.round
        })
        return WorkoutEngine.Live(
            guide: guide, session: 0, timeline: timeline,
            run: RunState(session: 0, index: index, startedAt: now.addingTimeInterval(-14 * 60)),
            stepEndsAt: now.addingTimeInterval(20), pausedRemaining: nil)
    }

    private func finished(_ live: WorkoutEngine.Live, _ outcome: WorkoutEngine.Outcome) -> WorkoutEngine.Finished {
        WorkoutEngine.Finished(
            guide: live.guide, session: live.session, timeline: live.timeline, run: live.run, finishedAt: now, outcome: outcome)
    }

    private func board(_ seconds: TimeInterval...) -> TimerBoard {
        var board = TimerBoard()
        for (i, s) in seconds.enumerated() {
            board.start(key: "free:\(i)", label: "T\(i)", guide: "", seconds: s, at: now)
        }
        return board
    }

    func testWorkoutRequestsOnceThenUpdatesOnlyOnChange() throws {
        var plan = LiveActivityPlan()
        let work = try live("work")
        guard case .request(let attributes, _) = plan.workout(live: work, finished: nil, at: now) else {
            return XCTFail("expected a request")
        }
        XCTAssertEqual(attributes.sessionName, "Séance A")
        XCTAssertNil(plan.workout(live: work, finished: nil, at: now))
        var paused = work
        paused.stepEndsAt = nil
        paused.pausedRemaining = 12
        guard case .update(let state) = plan.workout(live: paused, finished: nil, at: now) else {
            return XCTFail("expected an update")
        }
        XCTAssertTrue(state.isPaused)
    }

    func testCompletedRunEndsOnSeanceTermineeForTwoMinutes() throws {
        var plan = LiveActivityPlan()
        let work = try live("work")
        _ = plan.workout(live: work, finished: nil, at: now)
        let change = plan.workout(live: nil, finished: finished(work, .completed), at: now)
        guard case .end(let final?, .after(let date)) = change else { return XCTFail("expected an end on a final state") }
        XCTAssertEqual(final.finishedMinutes, 14)
        XCTAssertNil(final.stoppedEarly)
        XCTAssertEqual(date, now.addingTimeInterval(LiveActivityPlan.finishedFor))
        // The Bilan is still open: nothing more until it is saved or dropped.
        XCTAssertNil(plan.workout(live: nil, finished: finished(work, .completed), at: now))
        XCTAssertEqual(plan.workout(live: nil, finished: nil, at: now), .end(nil, .immediate))
        XCTAssertNil(plan.workout(live: nil, finished: nil, at: now))
    }

    func testStoppedRunEndsOnSeanceArretee() throws {
        var plan = LiveActivityPlan()
        let work = try live("work")
        _ = plan.workout(live: work, finished: nil, at: now)
        guard case .end(let final?, _) = plan.workout(live: nil, finished: finished(work, .stopped), at: now) else {
            return XCTFail("expected an end on a final state")
        }
        XCTAssertEqual(final.stoppedEarly, true)
    }

    func testDiscardedRunEndsAtOnce() throws {
        var plan = LiveActivityPlan()
        _ = plan.workout(live: try live("work"), finished: nil, at: now)
        XCTAssertEqual(plan.workout(live: nil, finished: nil, at: now), .end(nil, .immediate))
    }

    func testNewRunAfterTheFinalStateReplacesTheActivity() throws {
        var plan = LiveActivityPlan()
        let work = try live("work")
        _ = plan.workout(live: work, finished: nil, at: now)
        _ = plan.workout(live: nil, finished: finished(work, .completed), at: now)
        guard case .replace = plan.workout(live: work, finished: nil, at: now) else { return XCTFail("expected a replace") }
    }

    func testAdoptedWorkoutWaitsForTheEngineThenIsUpdatedOrEnded() throws {
        let work = try live("work")
        let attributes = LiveActivityContent.attributes(for: work)
        let state = try XCTUnwrap(LiveActivityContent.workout(work))

        var takenUp = LiveActivityPlan()
        takenUp.adopt(workout: attributes, state: state, timers: nil)
        XCTAssertNil(takenUp.workout(live: nil, finished: nil, at: now))
        // Same state as on screen: still updated once, so the stale date is the engine's.
        XCTAssertEqual(takenUp.workout(live: work, finished: nil, at: now), .update(state))
        XCTAssertNil(takenUp.endOrphanWorkout())

        var orphan = LiveActivityPlan()
        orphan.adopt(workout: attributes, state: state, timers: nil)
        XCTAssertEqual(orphan.endOrphanWorkout(), .end(nil, .immediate))
    }

    func testTimersRequestUpdateAndEnd() throws {
        var plan = LiveActivityPlan()
        XCTAssertNil(plan.timers(TimerBoard(), at: now))
        guard case .request = plan.timers(board(60, 120), at: now) else { return XCTFail("expected a request") }
        XCTAssertNil(plan.timers(board(60, 120), at: now))
        guard case .update = plan.timers(board(60), at: now) else { return XCTFail("expected an update") }
        XCTAssertEqual(plan.timers(TimerBoard(), at: now), .end)
    }

    /// A relaunch with a timer running: the restored board maps to what the adopted activity
    /// already shows, then the timer is cancelled. The activity must go.
    func testAdoptedTimersEndWhenTheRestoredBoardEmpties() throws {
        let running = board(300)
        let shown = try XCTUnwrap(LiveActivityContent.timers(running, at: now))
        var plan = LiveActivityPlan()
        plan.adopt(workout: nil, state: nil, timers: shown)
        // Before the restore the board is empty: the adopted activity waits.
        XCTAssertNil(plan.timers(TimerBoard(), at: now))
        XCTAssertEqual(plan.timers(running, at: now), .update(shown))
        XCTAssertNil(plan.endOrphanTimers())
        XCTAssertEqual(plan.timers(TimerBoard(), at: now), .end)
    }

    func testAdoptedTimersEndWhenNothingWasRestored() {
        var plan = LiveActivityPlan()
        plan.adopt(workout: nil, state: nil, timers: TimersActivityAttributes.ContentState(timers: []))
        XCTAssertNil(plan.timers(TimerBoard(), at: now))
        XCTAssertEqual(plan.endOrphanTimers(), .end)
    }

    func testLongTimersGetAWideEnoughClock() {
        XCTAssertEqual(ClockTemplate.template(for: 9 * 60), "0:00")
        XCTAssertEqual(ClockTemplate.template(for: 31 * 60), "00:00")
        XCTAssertEqual(ClockTemplate.template(for: 3 * 3600), "0:00:00")
    }
}
