import Foundation

// Workout logs (docs/hub-api.md §9.1): `LogIn` is what the app sends, `WorkoutLog` what
// the server keeps and answers.

/// How a session was logged: followed in the runner, added afterwards, or from the chat.
public enum LogSource: String, LenientEnum, CaseIterable {
    case timer
    case later
    case chat
    case unknown

    public static let unknownValue = LogSource.unknown
}

/// Effort felt on one round of an exercise, RPE 1 to 10 (`Effort` is left to the workout
/// runner's own type).
public struct LogEffort: Codable, Hashable, Sendable {
    public var round: Int?
    public var rpe: Int?
    public var note: String

    public init(round: Int?, rpe: Int?, note: String = "") {
        self.round = round
        self.rpe = rpe
        self.note = note
    }

    enum CodingKeys: String, CodingKey {
        case round, rpe, note
    }
}

extension LogEffort {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        round = try c.decodeIfPresent(Int.self, forKey: .round)
        rpe = try c.decodeIfPresent(Int.self, forKey: .rpe)
        note = try c.text(.note)
    }
}

public struct LogExercise: Codable, Hashable, Sendable {
    public var name: String
    public var reps: String
    public var load: String
    public var done: Bool
    public var efforts: [LogEffort]

    public init(name: String, reps: String = "", load: String = "", done: Bool = true, efforts: [LogEffort] = []) {
        self.name = name
        self.reps = reps
        self.load = load
        self.done = done
        self.efforts = efforts
    }

    enum CodingKeys: String, CodingKey {
        case name, reps, load, done, efforts
    }
}

extension LogExercise {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        reps = try c.text(.reps)
        load = try c.text(.load)
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? true
        efforts = try c.list([LogEffort].self, .efforts)
    }
}

public struct LogCircuit: Codable, Hashable, Sendable {
    public var name: String
    public var roundsDone: Int?
    public var roundsPlanned: Int?
    public var exercises: [LogExercise]

    public init(name: String, roundsDone: Int?, roundsPlanned: Int?, exercises: [LogExercise]) {
        self.name = name
        self.roundsDone = roundsDone
        self.roundsPlanned = roundsPlanned
        self.exercises = exercises
    }

    enum CodingKeys: String, CodingKey {
        case name, exercises
        case roundsDone = "rounds_done"
        case roundsPlanned = "rounds_planned"
    }
}

extension LogCircuit {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.text(.name)
        roundsDone = try c.decodeIfPresent(Int.self, forKey: .roundsDone)
        roundsPlanned = try c.decodeIfPresent(Int.self, forKey: .roundsPlanned)
        exercises = try c.list([LogExercise].self, .exercises)
    }
}

/// `POST /guides/{id}/logs`, `PUT /logs/{id}`: a whole session, sent again in full on an
/// edit. `tz`, `localDay` and `localTime` make the phone's own day and time win.
public struct LogIn: Codable, Hashable, Sendable {
    public var source: LogSource
    public var session: String
    public var startedAt: Date
    public var finishedAt: Date?
    public var durationSeconds: Double?
    public var completed: Bool
    /// 0 to 5.
    public var feeling: Int?
    public var notes: String
    public var circuits: [LogCircuit]
    public var tz: String?
    public var localDay: String?
    public var localTime: String?

    public init(
        source: LogSource, session: String, startedAt: Date, finishedAt: Date?, durationSeconds: Double?,
        completed: Bool, feeling: Int?, notes: String = "", circuits: [LogCircuit],
        timeZone: TimeZone? = nil
    ) {
        self.source = source
        self.session = session
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.durationSeconds = durationSeconds.map { $0.rounded() }
        self.completed = completed
        self.feeling = feeling
        self.notes = notes
        self.circuits = circuits
        if let timeZone {
            tz = timeZone.identifier
            localDay = LocalDay(startedAt, in: timeZone).description
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let parts = calendar.dateComponents([.hour, .minute], from: startedAt)
            localTime = LocalTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0).description
        }
    }

    enum CodingKeys: String, CodingKey {
        case source, session, completed, feeling, notes, circuits, tz
        case startedAt = "started_at"
        case finishedAt = "finished_at"
        case durationSeconds = "duration_seconds"
        case localDay = "local_day"
        case localTime = "local_time"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(source, forKey: .source)
        try c.encode(session, forKey: .session)
        try c.encode(startedAt, forKey: .startedAt)
        try c.encode(finishedAt, forKey: .finishedAt)
        // The hub keeps whole seconds (and truncates): send the nearest one.
        try c.encode(durationSeconds.map { $0.rounded() }, forKey: .durationSeconds)
        try c.encode(completed, forKey: .completed)
        try c.encode(feeling, forKey: .feeling)
        try c.encode(notes, forKey: .notes)
        try c.encode(circuits, forKey: .circuits)
        try c.encodeIfPresent(tz, forKey: .tz)
        try c.encodeIfPresent(localDay, forKey: .localDay)
        try c.encodeIfPresent(localTime, forKey: .localTime)
    }
}

/// A logged session, as the server keeps it.
public struct WorkoutLog: Codable, Hashable, Sendable, Identifiable, SpaceScoped {
    /// 12 hex characters.
    public var id: String
    public var guideID: String
    public var guideTitle: String
    public var source: LogSource
    public var session: String
    public var startedAt: Date?
    public var finishedAt: Date?
    public var durationSeconds: Double?
    public var completed: Bool
    public var feeling: Int?
    public var notes: String
    public var circuits: [LogCircuit]
    public var tz: String?
    public var localDay: String?
    public var localTime: String?
    public var loggedAt: Date?
    public var updatedAt: Date?
    /// The day and time it was done: the phone's own when it sent them.
    public var day: LocalDay
    public var time: String
    public var space: Space

    public init(
        id: String, guideID: String, guideTitle: String = "", source: LogSource = .timer, session: String,
        startedAt: Date? = nil, finishedAt: Date? = nil, durationSeconds: Double? = nil, completed: Bool = false,
        feeling: Int? = nil, notes: String = "", circuits: [LogCircuit] = [], tz: String? = nil,
        localDay: String? = nil, localTime: String? = nil, loggedAt: Date? = nil, updatedAt: Date? = nil,
        day: LocalDay, time: String = "", space: Space = .perso
    ) {
        self.id = id
        self.guideID = guideID
        self.guideTitle = guideTitle
        self.source = source
        self.session = session
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.durationSeconds = durationSeconds
        self.completed = completed
        self.feeling = feeling
        self.notes = notes
        self.circuits = circuits
        self.tz = tz
        self.localDay = localDay
        self.localTime = localTime
        self.loggedAt = loggedAt
        self.updatedAt = updatedAt
        self.day = day
        self.time = time
        self.space = space
    }

    enum CodingKeys: String, CodingKey {
        case id, source, session, completed, feeling, notes, circuits, tz, day, time, space
        case guideID = "guide_id"
        case guideTitle = "guide_title"
        case startedAt = "started_at"
        case finishedAt = "finished_at"
        case durationSeconds = "duration_seconds"
        case localDay = "local_day"
        case localTime = "local_time"
        case loggedAt = "logged_at"
        case updatedAt = "updated_at"
    }

    /// The log as the body of `PUT /logs/{id}`, to edit it.
    public var asLogIn: LogIn {
        var log = LogIn(
            source: source, session: session, startedAt: startedAt ?? loggedAt ?? .distantPast,
            finishedAt: finishedAt, durationSeconds: durationSeconds, completed: completed,
            feeling: feeling, notes: notes, circuits: circuits)
        log.tz = tz
        log.localDay = localDay
        log.localTime = localTime
        return log
    }
}

extension WorkoutLog {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        guideID = try c.text(.guideID)
        guideTitle = try c.text(.guideTitle)
        source = try c.decodeIfPresent(LogSource.self, forKey: .source) ?? .timer
        session = try c.text(.session)
        startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt)
        finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
        durationSeconds = try c.decodeIfPresent(Double.self, forKey: .durationSeconds)
        completed = try c.decodeIfPresent(Bool.self, forKey: .completed) ?? false
        feeling = try c.decodeIfPresent(Int.self, forKey: .feeling)
        notes = try c.text(.notes)
        circuits = try c.list([LogCircuit].self, .circuits)
        tz = try c.decodeIfPresent(String.self, forKey: .tz)
        localDay = try c.decodeIfPresent(String.self, forKey: .localDay)
        localTime = try c.decodeIfPresent(String.self, forKey: .localTime)
        loggedAt = try c.decodeIfPresent(Date.self, forKey: .loggedAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        day = try c.decode(LocalDay.self, forKey: .day)
        time = try c.text(.time)
        space = try c.decodeIfPresent(Space.self, forKey: .space) ?? .perso
    }
}

/// `POST /guides/{id}/logs`, `PUT /logs/{id}`
public struct LogResponse: Codable, Hashable, Sendable {
    public var log: WorkoutLog

    public init(log: WorkoutLog) {
        self.log = log
    }
}

/// `GET /logs/{id}`: the log, with its guide when it still exists.
public struct LogDetail: Codable, Hashable, Sendable {
    public var log: WorkoutLog
    public var guide: Guide?

    public init(log: WorkoutLog, guide: Guide? = nil) {
        self.log = log
        self.guide = guide
    }
}

public struct WeekCount: Codable, Hashable, Sendable, Identifiable {
    /// The Monday the week starts on.
    public var start: LocalDay
    public var sessions: Int

    public init(start: LocalDay, sessions: Int) {
        self.start = start
        self.sessions = sessions
    }

    public var id: LocalDay { start }
}

/// `GET /logs?from=&to=`: a period of logs, the latest weeks' counts and the very last log.
public struct LogsPeriod: Codable, Hashable, Sendable {
    public var from: LocalDay
    public var to: LocalDay
    public var logs: [WorkoutLog]
    public var weeks: [WeekCount]
    public var latest: WorkoutLog?

    public init(from: LocalDay, to: LocalDay, logs: [WorkoutLog] = [], weeks: [WeekCount] = [], latest: WorkoutLog? = nil) {
        self.from = from
        self.to = to
        self.logs = logs
        self.weeks = weeks
        self.latest = latest
    }
}

/// `GET /exercises/history`: each time an exercise was logged, newest first.
public struct ExerciseHistory: Codable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public var logID: String?
        public var day: LocalDay?
        public var session: String
        public var reps: String
        public var load: String
        public var done: Bool
        public var efforts: [LogEffort]

        public init(
            logID: String? = nil, day: LocalDay? = nil, session: String = "", reps: String = "", load: String = "",
            done: Bool = true, efforts: [LogEffort] = []
        ) {
            self.logID = logID
            self.day = day
            self.session = session
            self.reps = reps
            self.load = load
            self.done = done
            self.efforts = efforts
        }

        enum CodingKeys: String, CodingKey {
            case day, session, reps, load, done, efforts
            case logID = "log_id"
        }
    }

    public var name: String
    public var entries: [Entry]

    public init(name: String, entries: [Entry] = []) {
        self.name = name
        self.entries = entries
    }
}

extension ExerciseHistory.Entry {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        logID = try c.decodeIfPresent(String.self, forKey: .logID)
        day = try c.decodeIfPresent(String.self, forKey: .day).flatMap { LocalDay($0) }
        session = try c.text(.session)
        reps = try c.text(.reps)
        load = try c.text(.load)
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? true
        efforts = try c.list([LogEffort].self, .efforts)
    }
}
