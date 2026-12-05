import Foundation

extension Timeline {
    /// What a set of reps counts for in a session's estimated length.
    public static let repsSetSeconds = 45

    public var estimatedSeconds: Int {
        steps.reduce(0) { total, step in
            total + (step.seconds > 0 ? step.seconds : (step.kind == .work ? Self.repsSetSeconds : 0))
        }
    }
}

extension SessionPlan {
    /// `estimate` of the web app.
    public var estimatedSeconds: Int { timeline.estimatedSeconds }

    /// "~42 min", to the nearest minute and never under one.
    public var estimateLabel: String {
        let minutes = (Double(estimatedSeconds) / 60).rounded(.toNearestOrAwayFromZero)
        return "~" + Formatters.duration(max(1, Int(minutes)) * 60)
    }
}
