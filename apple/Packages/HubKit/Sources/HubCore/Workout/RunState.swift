import Foundation

/// A workout in progress, saved on the device at every step (`run:<guideId>` in `local.json`).
public struct RunState: Hashable, Sendable, Codable {
    /// A saved run can be taken up again for this long after its last step.
    public static let lifetime: TimeInterval = 6 * 3600

    /// The session's index in the guide.
    public var session: Int
    public var index: Int
    /// The timeline indices of the work steps done.
    public var done: Set<Int>
    public var efforts: [ExerciseRef: [Effort]]
    public var startedAt: Date
    public var updated: Date

    public init(
        session: Int,
        index: Int = 0,
        done: Set<Int> = [],
        efforts: [ExerciseRef: [Effort]] = [:],
        startedAt: Date,
        updated: Date? = nil
    ) {
        self.session = session
        self.index = index
        self.done = done
        self.efforts = efforts
        self.startedAt = startedAt
        self.updated = updated ?? startedAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: WireKey.self)
        guard let session = try c.value(Int.self, "session"), let startedAt = try c.value(Date.self, "started_at") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "A run with no session or start"))
        }
        self.init(
            session: session,
            index: try c.value(Int.self, "index") ?? 0,
            done: try c.value(Set<Int>.self, "done") ?? [],
            efforts: try c.value([ExerciseRef: [Effort]].self, "efforts") ?? [:],
            startedAt: startedAt,
            updated: try c.value(Date.self, "updated")
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: WireKey.self)
        try c.put(session, "session")
        try c.put(index, "index")
        try c.put(done.sorted(), "done")
        try c.put(efforts, "efforts")
        try c.put(startedAt, "started_at")
        try c.put(updated, "updated")
    }

    public func isResumable(at now: Date) -> Bool {
        now.timeIntervalSince(updated) < Self.lifetime
    }

    /// True when entering `session` should pick this run up instead of starting over.
    public func resumes(session: Int, at now: Date) -> Bool {
        self.session == session && isResumable(at: now)
    }

    /// This run fitted to the programme as it is now, or nil when it cannot be taken up:
    /// too old, its session gone, or nothing left to run. The programme may have been
    /// shortened since, so the step is clamped and what points past the end is dropped.
    public func resumed(in timeline: Timeline, sessionCount: Int, at now: Date) -> RunState? {
        guard (0..<sessionCount).contains(session), isResumable(at: now), !timeline.isEmpty else { return nil }
        var run = self
        run.index = min(max(index, 0), timeline.count - 1)
        run.done = done.filter { timeline.steps.indices.contains($0) && timeline.steps[$0].kind == .work }
        let refs = Set(timeline.steps.map(\.ref))
        run.efforts = efforts.filter { refs.contains($0.key) }
        return run
    }

    public mutating func move(to index: Int, at now: Date) {
        self.index = index
        updated = now
    }

    public mutating func markDone(_ index: Int, at now: Date) {
        done.insert(index)
        updated = now
    }

    /// Rates one round of an exercise, replacing what that round had.
    public mutating func rate(_ ref: ExerciseRef, round: Int, rpe: Int?, note: String?, at now: Date) {
        let list = (efforts[ref] ?? []).setting(round: round, rpe: rpe, note: note)
        efforts[ref] = list.isEmpty ? nil : list
        updated = now
    }

    public func draft(for session: SessionPlan, timeline: Timeline) -> LogDraft {
        LogDraft(session: session, timeline: timeline, done: done, efforts: efforts)
    }

    /// The rounds done but not rated, in timeline order: the "À noter" queue of the Bilan.
    public func unrated(in timeline: Timeline) -> [PendingRating] {
        timeline.steps.enumerated().compactMap { i, step in
            guard step.kind == .work, done.contains(i),
                  (efforts[step.ref] ?? []).effort(round: step.round) == nil
            else { return nil }
            return PendingRating(step: i, ref: step.ref, round: step.round)
        }
    }

    public struct PendingRating: Hashable, Sendable {
        public let step: Int
        public let ref: ExerciseRef
        public let round: Int
    }
}
