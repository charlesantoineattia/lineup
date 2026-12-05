import Foundation
import HubCore

#if os(iOS)
    import ActivityKit
#endif

/// The workout Live Activity (DESIGN §11.2), shared by the app, which starts and updates it, and
/// the widget extension, which draws it. The types build on every platform so the Mac snapshots
/// can draw the same views; only the `ActivityAttributes` conformance is iOS's.
public struct WorkoutActivityAttributes: Codable, Hashable, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var phase: Timeline.Step.Kind
        /// The exercise on screen: the current one on a work step, the upcoming one during a rest.
        public var exercise: String
        /// "12 répétitions · 16 kg".
        public var amount: String
        /// True during a rest or "Prêt ?": the exercise is the one coming next ("À suivre").
        public var isUpcoming: Bool
        /// The plan's reps on a reps step ("12", "10 par côté"); `nil` on a timed step.
        public var reps: String?
        /// When the current step started and ends; `nil` on a reps step or while paused.
        public var stepStartedAt: Date?
        public var stepEndsAt: Date?
        /// The step's planned length, to draw the ring while paused.
        public var stepSeconds: Int
        public var pausedRemaining: TimeInterval?
        public var round: Int
        public var rounds: Int
        /// The shown exercise among the session's work steps: "4/9".
        public var position: Int
        public var positions: Int
        /// The exercise after the shown one; `nil` on the last one.
        public var next: String?
        /// Set once the session is over: its length in minutes.
        public var finishedMinutes: Int?
        /// True when the session was stopped before its end ("Séance arrêtée").
        public var stoppedEarly: Bool?

        public init(
            phase: Timeline.Step.Kind, exercise: String, amount: String = "", isUpcoming: Bool = false,
            reps: String? = nil, stepStartedAt: Date? = nil, stepEndsAt: Date? = nil, stepSeconds: Int = 0,
            pausedRemaining: TimeInterval? = nil, round: Int = 1, rounds: Int = 1, position: Int = 1,
            positions: Int = 1, next: String? = nil, finishedMinutes: Int? = nil, stoppedEarly: Bool? = nil
        ) {
            self.phase = phase
            self.exercise = exercise
            self.amount = amount
            self.isUpcoming = isUpcoming
            self.reps = reps
            self.stepStartedAt = stepStartedAt
            self.stepEndsAt = stepEndsAt
            self.stepSeconds = stepSeconds
            self.pausedRemaining = pausedRemaining
            self.round = round
            self.rounds = rounds
            self.position = position
            self.positions = positions
            self.next = next
            self.finishedMinutes = finishedMinutes
            self.stoppedEarly = stoppedEarly
        }

        public var isFinished: Bool { finishedMinutes != nil }
        public var isPaused: Bool { pausedRemaining != nil }
        public var isReps: Bool { reps != nil && phase == .work }

        /// The running countdown's interval, when there is one to tick.
        public var countdown: ClosedRange<Date>? {
            guard !isFinished, !isPaused, let start = stepStartedAt, let end = stepEndsAt, end > start else { return nil }
            return start...end
        }

        /// The elapsed fraction of the step, for a ring that cannot tick (paused, or a picture).
        public func elapsedFraction(at now: Date) -> Double {
            if isFinished || isReps { return 1 }
            if let remaining = pausedRemaining {
                return stepSeconds > 0 ? min(1, max(0, 1 - remaining / Double(stepSeconds))) : 0
            }
            guard let start = stepStartedAt, let end = stepEndsAt, end > start else { return 0 }
            return min(1, max(0, now.timeIntervalSince(start) / end.timeIntervalSince(start)))
        }
    }

    public var guideID: String
    public var session: Int
    public var sessionName: String

    public init(guideID: String, session: Int, sessionName: String) {
        self.guideID = guideID
        self.session = session
        self.sessionName = sessionName
    }

    /// `hub://workout/<guideId>/<sessionIndex>`: the runner, or its Bilan once the run is over.
    public var url: URL? {
        var components = URLComponents()
        components.scheme = "hub"
        components.host = "workout"
        components.path = "/\(guideID)/\(session)"
        return components.url
    }
}

#if os(iOS)
    extension WorkoutActivityAttributes: ActivityAttributes {}
#endif
