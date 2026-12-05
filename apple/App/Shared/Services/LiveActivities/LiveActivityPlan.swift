import Foundation
import HubCore
import HubIntents

/// The driver's decisions, kept free of ActivityKit so the Mac test bundle runs them: what each
/// activity shows now, and the request, update or end that brings it to what the engines say.
struct LiveActivityPlan: Sendable {
    /// How long "Séance terminée" or "Séance arrêtée" stays (DESIGN §11.2).
    static let finishedFor: TimeInterval = 120

    enum Dismissal: Hashable, Sendable {
        case immediate
        case after(Date)
    }

    enum WorkoutChange: Hashable, Sendable {
        case request(WorkoutActivityAttributes, WorkoutActivityAttributes.ContentState)
        case update(WorkoutActivityAttributes.ContentState)
        /// Ends the activity on screen at once, then requests a new one.
        case replace(WorkoutActivityAttributes, WorkoutActivityAttributes.ContentState)
        case end(WorkoutActivityAttributes.ContentState?, Dismissal)
    }

    enum TimersChange: Hashable, Sendable {
        case request(TimersActivityAttributes.ContentState)
        case update(TimersActivityAttributes.ContentState)
        case end
    }

    struct Workout: Hashable, Sendable {
        /// The activity's attributes while there is one on screen.
        var attributes: WorkoutActivityAttributes?
        var state: WorkoutActivityAttributes.ContentState?
        var startedAt: Date?
        /// Taken over from an earlier launch; the engine has not taken the run up yet.
        var adopted = false
        /// Ended on its final state, on screen until the system dismisses it.
        var ending = false
    }

    struct Timers: Hashable, Sendable {
        var isShown = false
        var state: TimersActivityAttributes.ContentState?
        var adopted = false
    }

    var workout = Workout()
    var timers = Timers()

    mutating func adopt(
        workout attributes: WorkoutActivityAttributes?, state: WorkoutActivityAttributes.ContentState?,
        timers timersState: TimersActivityAttributes.ContentState?
    ) {
        if let attributes, let state, !state.isFinished {
            workout = Workout(attributes: attributes, state: state, adopted: true)
        }
        if let timersState {
            timers = Timers(isShown: true, state: timersState, adopted: true)
        }
    }

    // MARK: Workout

    mutating func workout(live: WorkoutEngine.Live?, finished: WorkoutEngine.Finished?, at now: Date) -> WorkoutChange? {
        if let live, let state = LiveActivityContent.workout(live) {
            let attributes = LiveActivityContent.attributes(for: live)
            let previous = workout
            workout = Workout(attributes: attributes, state: state, startedAt: live.run.startedAt)
            guard let shown = previous.attributes else { return .request(attributes, state) }
            if shown != attributes || previous.ending { return .replace(attributes, state) }
            return previous.state == state && !previous.adopted ? nil : .update(state)
        }
        guard let attributes = workout.attributes, !workout.adopted else { return nil }
        if workout.ending {
            // The Bilan was saved or dropped: the final state goes with it.
            guard finished == nil else { return nil }
            workout = Workout()
            return .end(nil, .immediate)
        }
        guard let finished, let last = workout.state, finished.guide.id == attributes.guideID,
              finished.session == attributes.session
        else {
            workout = Workout()
            return .end(nil, .immediate)
        }
        let final = LiveActivityContent.finished(
            last, startedAt: workout.startedAt ?? finished.run.startedAt, at: finished.finishedAt,
            stopped: finished.outcome == .stopped)
        workout.state = final
        workout.ending = true
        return .end(final, .after(now.addingTimeInterval(Self.finishedFor)))
    }

    /// The engine has had its chance to take up the run of an earlier launch and did not.
    mutating func endOrphanWorkout() -> WorkoutChange? {
        guard workout.adopted else { return nil }
        workout = Workout()
        return .end(nil, .immediate)
    }

    /// The request failed (Live Activities off): nothing is on screen.
    mutating func workoutRequestFailed() {
        workout = Workout()
    }

    // MARK: Timers

    mutating func timers(_ board: TimerBoard, at now: Date) -> TimersChange? {
        guard let state = LiveActivityContent.timers(board, at: now) else {
            // An adopted activity waits for the board to be restored (`endOrphanTimers`).
            guard timers.isShown, !timers.adopted else { return nil }
            timers = Timers()
            return .end
        }
        let previous = timers
        timers = Timers(isShown: true, state: state)
        guard previous.isShown else { return .request(state) }
        return previous.state == state && !previous.adopted ? nil : .update(state)
    }

    /// The board is restored and empty: an activity left from an earlier launch goes.
    mutating func endOrphanTimers() -> TimersChange? {
        guard timers.adopted else { return nil }
        timers = Timers()
        return .end
    }

    mutating func timersRequestFailed() {
        timers = Timers()
    }
}
