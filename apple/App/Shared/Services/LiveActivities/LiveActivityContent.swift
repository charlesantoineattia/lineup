import Foundation
import HubCore
import HubIntents

/// What the two Live Activities show, computed from the engines' state. Kept free of ActivityKit
/// so the Mac test bundle checks it.
enum LiveActivityContent {
    /// How long past a step's end the activity waits for the app before it reads as stale.
    static let staleGrace: TimeInterval = 20

    static func attributes(for live: WorkoutEngine.Live) -> WorkoutActivityAttributes {
        let name = live.guide.sessions.indices.contains(live.session) ? live.guide.sessions[live.session].name : ""
        return WorkoutActivityAttributes(guideID: live.guide.id, session: live.session, sessionName: name)
    }

    static func workout(_ live: WorkoutEngine.Live) -> WorkoutActivityAttributes.ContentState? {
        guard live.guide.sessions.indices.contains(live.session) else { return nil }
        let plan = live.guide.sessions[live.session]
        let timeline = live.timeline
        guard let step = timeline[live.run.index] else { return nil }

        let focus = timeline.focus(at: live.run.index)
        let shownStep = focus.shown.flatMap { timeline[$0] }
        let exercise = shownStep.flatMap { plan.exercise(of: $0) }
        let then = focus.then.flatMap { timeline[$0] }.flatMap { plan.exercise(of: $0) }
        let works = timeline.workIndices
        let position = focus.shown.flatMap { works.firstIndex(of: $0) }.map { $0 + 1 } ?? works.count
        let circuit = shownStep?.circuit ?? step.circuit
        let rounds = plan.circuits.indices.contains(circuit) ? max(1, plan.circuits[circuit].rounds) : 1

        let isReps = step.kind == .work && !step.isCountdown
        let paused = live.pausedRemaining
        let endsAt = (isReps || paused != nil) ? nil : live.stepEndsAt
        let startedAt = endsAt.map { $0.addingTimeInterval(-TimeInterval(step.seconds)) }

        return WorkoutActivityAttributes.ContentState(
            phase: step.kind,
            exercise: exercise?.name ?? step.kind.label,
            // On a reps step the clock already says "12 rép.": only the load is left to say.
            amount: (isReps ? exercise?.load : exercise?.amountAndLoad) ?? "",
            isUpcoming: step.kind != .work && exercise != nil,
            reps: isReps ? (exercise?.reps ?? "") : nil,
            stepStartedAt: startedAt,
            stepEndsAt: endsAt,
            stepSeconds: step.seconds,
            pausedRemaining: isReps ? nil : paused,
            round: shownStep?.round ?? step.round,
            rounds: rounds,
            position: position,
            positions: works.count,
            next: then?.name
        )
    }

    /// The last state, turned into "Séance terminée · 42 min" or "Séance arrêtée · 12 min".
    static func finished(
        _ state: WorkoutActivityAttributes.ContentState, startedAt: Date, at now: Date, stopped: Bool = false
    ) -> WorkoutActivityAttributes.ContentState {
        var state = state
        state.finishedMinutes = max(1, Int((now.timeIntervalSince(startedAt) / 60).rounded()))
        state.stoppedEarly = stopped ? true : nil
        state.stepStartedAt = nil
        state.stepEndsAt = nil
        state.pausedRemaining = nil
        return state
    }

    static func staleDate(for state: WorkoutActivityAttributes.ContentState) -> Date? {
        state.countdown.map { $0.upperBound.addingTimeInterval(staleGrace) }
    }

    /// Ringing first, then the running timers soonest first, then the paused ones; four at most.
    static func timers(_ board: TimerBoard, at now: Date) -> TimersActivityAttributes.ContentState? {
        guard !board.isEmpty else { return nil }
        let ordered = board.ringing + board.running(at: now)
        let shown = ordered.prefix(TimersActivityAttributes.shownTimers).map { timer in
            TimersActivityAttributes.ContentState.Timer(
                key: timer.key,
                label: timer.label,
                guide: timer.guide,
                start: timer.end.addingTimeInterval(-timer.total),
                end: timer.end,
                pausedRemaining: timer.isPaused && !timer.done ? timer.remaining(at: now) : nil,
                ringing: timer.done
            )
        }
        return TimersActivityAttributes.ContentState(timers: Array(shown), more: max(0, ordered.count - shown.count))
    }
}
