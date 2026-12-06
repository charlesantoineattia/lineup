import Foundation

// What a log holds per circuit and exercise (`circuits` of a log, docs/hub-api.md §9.1).
// Decoding follows the server's own nulls the way the web app's `formFromLog` did, so one
// odd stored log never fails a whole list.

/// The effort felt on one round of an exercise: a rating (RPE 1 to 10), a note, or both.
public struct Effort: Hashable, Sendable, Codable {
    public var round: Int
    public var rpe: Int?
    public var note: String

    public init(round: Int, rpe: Int? = nil, note: String = "") {
        self.round = round
        self.rpe = rpe
        self.note = note
    }

    /// Throws on a null round; lists of efforts read through `EffortList`, which drops it.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: WireKey.self)
        guard let round = try c.value(Int.self, "round") else {
            throw DecodingError.valueNotFound(Int.self, .init(
                codingPath: decoder.codingPath + [WireKey("round")],
                debugDescription: "An effort with no round"
            ))
        }
        self.init(round: round, rpe: try c.value(Int.self, "rpe"), note: try c.value(String.self, "note") ?? "")
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: WireKey.self)
        try c.put(round, "round")
        try c.put(rpe, "rpe")
        try c.put(note, "note")
    }
}

/// A stored list of efforts, the ones with a null round left out.
public struct EffortList: Decodable, Hashable, Sendable {
    public let efforts: [Effort]

    public init(from decoder: any Decoder) throws {
        var list = try decoder.unkeyedContainer()
        var efforts: [Effort] = []
        while !list.isAtEnd {
            if let effort = try list.decode(Optional<Stored>.self)?.effort {
                efforts.append(effort)
            }
        }
        self.efforts = efforts
    }

    private struct Stored: Decodable {
        let effort: Effort?

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: WireKey.self)
            effort = try c.value(Int.self, "round").map { round in
                Effort(round: round, rpe: try c.value(Int.self, "rpe"), note: try c.value(String.self, "note") ?? "")
            }
        }
    }
}

public struct LoggedCircuit: Hashable, Sendable, Codable {
    public var name: String
    public var roundsPlanned: Int {
        didSet { roundsPlannedWasMissing = false }
    }
    public var roundsDone: Int {
        didSet { roundsDoneWasMissing = false }
    }
    public var exercises: [LoggedExercise]
    /// The stored log had no count there: the history card shows "?" in its place. The log
    /// form starts from `known`, and neither flag takes part in `==` or `hash`.
    public private(set) var roundsDoneWasMissing = false
    public private(set) var roundsPlannedWasMissing = false

    public init(name: String, roundsPlanned: Int, roundsDone: Int, exercises: [LoggedExercise]) {
        self.name = name
        self.roundsPlanned = roundsPlanned
        self.roundsDone = roundsDone
        self.exercises = exercises
    }

    /// A circuit of a stored log, its counts possibly null (`formFromLog` of the web app):
    /// none done when unknown, and never fewer planned than done, nor fewer than one.
    public init(name: String, storedRoundsPlanned: Int?, storedRoundsDone: Int?, exercises: [LoggedExercise]) {
        let done = max(0, storedRoundsDone ?? 0)
        self.init(
            name: name,
            roundsPlanned: max(storedRoundsPlanned ?? 1, done, 1),
            roundsDone: done,
            exercises: exercises
        )
        roundsDoneWasMissing = storedRoundsDone == nil
        roundsPlannedWasMissing = storedRoundsPlanned == nil
    }

    /// The same counts as plain numbers, as the log form edits them.
    public var known: LoggedCircuit {
        LoggedCircuit(name: name, roundsPlanned: roundsPlanned, roundsDone: roundsDone, exercises: exercises)
    }

    public static func == (lhs: LoggedCircuit, rhs: LoggedCircuit) -> Bool {
        lhs.name == rhs.name
            && lhs.roundsPlanned == rhs.roundsPlanned
            && lhs.roundsDone == rhs.roundsDone
            && lhs.exercises == rhs.exercises
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(roundsPlanned)
        hasher.combine(roundsDone)
        hasher.combine(exercises)
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: WireKey.self)
        self.init(
            name: try c.value(String.self, "name") ?? "",
            storedRoundsPlanned: try c.value(Int.self, "rounds_planned"),
            storedRoundsDone: try c.value(Int.self, "rounds_done"),
            exercises: try c.value([LoggedExercise].self, "exercises") ?? []
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: WireKey.self)
        try c.put(name, "name")
        try c.put(roundsPlanned, "rounds_planned")
        try c.put(roundsDone, "rounds_done")
        try c.put(exercises, "exercises")
    }
}

public struct LoggedExercise: Hashable, Sendable, Codable {
    public var name: String
    public var reps: String
    public var load: String
    public var done: Bool
    public var efforts: [Effort]

    public init(name: String, reps: String, load: String, done: Bool = true, efforts: [Effort] = []) {
        self.name = name
        self.reps = reps
        self.load = load
        self.done = done
        self.efforts = efforts
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: WireKey.self)
        self.init(
            name: try c.value(String.self, "name") ?? "",
            reps: try c.text("reps") ?? "",
            load: try c.value(String.self, "load") ?? "",
            done: try c.value(Bool.self, "done") ?? true,
            efforts: try c.value(EffortList.self, "efforts")?.efforts ?? []
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: WireKey.self)
        try c.put(name, "name")
        try c.put(reps, "reps")
        try c.put(load, "load")
        try c.put(done, "done")
        try c.put(efforts, "efforts")
    }
}
