import Foundation

/// The session and circuits of a log, as the log form edits them and `LogIn` sends them.
public struct LogDraft: Hashable, Sendable, Codable {
    public var session: String
    public var circuits: [LoggedCircuit]

    public init(session: String, circuits: [LoggedCircuit]) {
        self.session = session
        self.circuits = circuits
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: WireKey.self)
        session = try c.value(String.self, "session") ?? ""
        circuits = try c.value([LoggedCircuit].self, "circuits") ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: WireKey.self)
        try c.put(session, "session")
        try c.put(circuits, "circuits")
    }
}

extension LogDraft {
    /// The end-of-session form: the plan, rounds as done and the efforts given during the
    /// run (`draftLog` of the web app).
    public init(
        session: SessionPlan,
        timeline: Timeline,
        done: Set<Int>,
        efforts: [ExerciseRef: [Effort]] = [:]
    ) {
        let rounds = Self.roundsDone(session: session, timeline: timeline, done: done)
        self.init(
            session: session.name,
            circuits: session.circuits.enumerated().map { c, circuit in
                LoggedCircuit(
                    name: circuit.name,
                    roundsPlanned: max(1, circuit.rounds),
                    roundsDone: rounds[c],
                    exercises: circuit.exercises.enumerated().map { e, exercise in
                        LoggedExercise(
                            name: exercise.name,
                            reps: exercise.plannedReps,
                            load: exercise.load,
                            done: true,
                            efforts: efforts[ExerciseRef(circuit: c, exercise: e)] ?? []
                        )
                    }
                )
            }
        )
    }

    /// A session added afterwards: every round done, the plan's reps and loads
    /// (`plannedLog` of the web app).
    public static func planned(_ session: SessionPlan) -> LogDraft {
        var log = LogDraft(session: session, timeline: Timeline(steps: []), done: [])
        for c in log.circuits.indices {
            log.circuits[c].roundsDone = log.circuits[c].roundsPlanned
        }
        return log
    }

    /// A round counts once its last exercise was done.
    public static func roundsDone(session: SessionPlan, timeline: Timeline, done: Set<Int>) -> [Int] {
        session.circuits.enumerated().map { c, circuit in
            let last = circuit.exercises.count - 1
            return timeline.steps.enumerated().reduce(0) { rounds, item in
                let (i, step) = item
                guard step.kind == .work, step.circuit == c, step.exercise == last, done.contains(i) else {
                    return rounds
                }
                return max(rounds, step.round)
            }
        }
    }

    /// Efforts of rounds no longer done dropped (`finalLog` of the web app).
    public func finalized() -> LogDraft {
        var log = self
        for c in log.circuits.indices {
            let roundsDone = log.circuits[c].roundsDone
            for e in log.circuits[c].exercises.indices {
                log.circuits[c].exercises[e].efforts.removeAll { $0.round > roundsDone }
            }
        }
        return log
    }

    /// `completed` of the log sent.
    public var isCompleted: Bool {
        circuits.allSatisfy { $0.roundsDone >= $0.roundsPlanned }
    }

    public var effortsByExercise: [ExerciseRef: [Effort]] {
        var result: [ExerciseRef: [Effort]] = [:]
        for (c, circuit) in circuits.enumerated() {
            for (e, exercise) in circuit.exercises.enumerated() where !exercise.efforts.isEmpty {
                result[ExerciseRef(circuit: c, exercise: e)] = exercise.efforts
            }
        }
        return result
    }
}

extension LoggedCircuit {
    /// The `RoundPicker` pills: a tap on pill k sets k rounds done, a tap on the last done
    /// pill takes it back (`tapRound` of the web app).
    public static func roundsDone(afterTapping round: Int, done: Int) -> Int {
        done == round ? round - 1 : round
    }

    /// A round outside the pills `1...roundsPlanned` changes nothing.
    public mutating func tapRound(_ round: Int) {
        guard round >= 1, round <= roundsPlanned else { return }
        roundsDone = min(max(Self.roundsDone(afterTapping: round, done: roundsDone), 0), roundsPlanned)
    }

    public var isShort: Bool { roundsDone < roundsPlanned }

    /// "2/3", or "?" for a count the stored log did not have.
    public var roundsFraction: String {
        let done = roundsDoneWasMissing ? "?" : String(roundsDone)
        let planned = roundsPlannedWasMissing ? "?" : String(roundsPlanned)
        return "\(done)/\(planned)"
    }
}

extension LoggedExercise {
    public mutating func setEffort(round: Int, rpe: Int?, note: String?) {
        efforts = efforts.setting(round: round, rpe: rpe, note: note)
    }
}
