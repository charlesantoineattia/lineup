import Foundation

/// Everything the log form edits (DESIGN §7.6), for a new log or a stored one.
public struct LogForm: Hashable, Sendable {
    public var draft: LogDraft
    public var day: LocalDay
    public var time: LocalTime?
    public var minutes: Int?
    public var feeling: Feeling?
    public var notes: String

    public init(
        draft: LogDraft,
        day: LocalDay,
        time: LocalTime?,
        minutes: Int? = nil,
        feeling: Feeling? = nil,
        notes: String = ""
    ) {
        self.draft = draft
        self.day = day
        self.time = time
        self.minutes = minutes
        self.feeling = feeling
        self.notes = notes
    }

    /// The form of a stored log (`formFromLog` of the web app). Its circuits come decoded
    /// already, so null round counts are 0 done and at least as many planned, and the form
    /// shows them as plain numbers: only the history card reads "?".
    public init(
        session: String,
        day: LocalDay,
        time: LocalTime?,
        durationSeconds: Double?,
        feeling: Int?,
        notes: String,
        circuits: [LoggedCircuit]
    ) {
        self.init(
            draft: LogDraft(session: session, circuits: circuits.map(\.known)),
            day: day,
            time: time,
            minutes: Self.minutes(durationSeconds),
            feeling: Feeling(logValue: feeling),
            notes: notes
        )
    }

    /// A session added afterwards, every round done, at `day` and `time`.
    public static func adding(_ session: SessionPlan, day: LocalDay, time: LocalTime) -> LogForm {
        LogForm(draft: .planned(session), day: day, time: time)
    }

    /// Whole minutes, nil for a missing duration or one that rounds to none (the field
    /// runs from 1 to 600).
    public static func minutes(_ durationSeconds: Double?) -> Int? {
        guard let seconds = durationSeconds, seconds.isFinite, seconds > 0 else { return nil }
        let minutes = Int(min(seconds, 1e9) / 60 + 0.5)
        return minutes > 0 ? minutes : nil
    }
}
