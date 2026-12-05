import Foundation

/// Every screen of a session in order: a short "get ready", then each exercise of each
/// round with the rests between them, circuit after circuit.
public struct Timeline: Hashable, Sendable, Codable {
    public static let prepareSeconds = 10

    public let steps: [Step]

    public init(steps: [Step]) {
        self.steps = steps
    }

    public init(_ session: SessionPlan) {
        var steps: [Step] = []
        let circuits = session.circuits
        for (c, circuit) in circuits.enumerated() {
            let exercises = circuit.exercises
            for round in 1...max(1, circuit.rounds) {
                for (e, exercise) in exercises.enumerated() {
                    if steps.isEmpty {
                        steps.append(Step(.prepare, seconds: Self.prepareSeconds, circuit: c, round: round, exercise: e))
                    }
                    steps.append(Step(.work, seconds: exercise.duration, circuit: c, round: round, exercise: e))

                    let rest: Int
                    let kind: Step.Kind
                    if e < exercises.count - 1 {
                        (rest, kind) = (exercise.rest ?? circuit.restBetweenExercises, .rest)
                    } else if round < max(1, circuit.rounds) {
                        (rest, kind) = (circuit.restBetweenRounds, .roundRest)
                    } else if c < circuits.count - 1 {
                        let after = circuit.restAfter > 0 ? circuit.restAfter : circuit.restBetweenRounds
                        (rest, kind) = (after, .circuitRest)
                    } else {
                        (rest, kind) = (0, .rest)
                    }
                    if rest > 0 {
                        steps.append(Step(kind, seconds: rest, circuit: c, round: round, exercise: e))
                    }
                }
            }
        }
        self.steps = steps
    }

    public var count: Int { steps.count }
    public var isEmpty: Bool { steps.isEmpty }
    public subscript(index: Int) -> Step? { steps.indices.contains(index) ? steps[index] : nil }

    /// The next work step after `index`, for "Ensuite".
    public func nextWork(after index: Int) -> Int? {
        guard index < steps.count - 1 else { return nil }
        let from = max(index + 1, 0)
        return steps[from...].firstIndex { $0.kind == .work }
    }

    public func progress(at index: Int) -> Double {
        steps.isEmpty ? 0 : Double(min(max(index, 0), steps.count)) / Double(steps.count)
    }

    /// On a work step, that exercise and the one after; during a rest, the upcoming
    /// exercise ("À suivre") and the one after it. An index out of range is clamped.
    public func focus(at index: Int) -> Focus {
        guard !steps.isEmpty else { return Focus(shown: nil, then: nil, isUpcoming: false) }
        let index = min(max(index, 0), steps.count - 1)
        if steps[index].kind == .work {
            return Focus(shown: index, then: nextWork(after: index), isUpcoming: false)
        }
        guard let upcoming = nextWork(after: index) else {
            return Focus(shown: nil, then: nil, isUpcoming: true)
        }
        return Focus(shown: upcoming, then: nextWork(after: upcoming), isUpcoming: true)
    }

    public var workIndices: [Int] { steps.indices.filter { steps[$0].kind == .work } }

    public struct Focus: Hashable, Sendable {
        /// nil on the last rest.
        public let shown: Int?
        public let then: Int?
        public let isUpcoming: Bool
    }

    public struct Step: Hashable, Sendable, Codable {
        public enum Kind: String, Hashable, Sendable, Codable, CaseIterable {
            case prepare
            case work
            case rest
            case roundRest = "round-rest"
            case circuitRest = "circuit-rest"

            public var label: String {
                switch self {
                case .prepare: CoreText.string("core.phase.prepare")
                case .work: CoreText.string("core.phase.work")
                case .rest: CoreText.string("core.phase.rest")
                case .roundRest: CoreText.string("core.phase.round-rest")
                case .circuitRest: CoreText.string("core.phase.circuit-rest")
                }
            }

            public var isRest: Bool { self == .rest || self == .roundRest || self == .circuitRest }
        }

        public let kind: Kind
        /// 0 on a reps work step: no countdown, the person taps when done.
        public let seconds: Int
        public let circuit: Int
        public let round: Int
        public let exercise: Int

        public init(_ kind: Kind, seconds: Int, circuit: Int, round: Int, exercise: Int) {
            self.kind = kind
            self.seconds = seconds
            self.circuit = circuit
            self.round = round
            self.exercise = exercise
        }

        public var ref: ExerciseRef { ExerciseRef(circuit: circuit, exercise: exercise) }
        public var isCountdown: Bool { seconds > 0 }
    }
}

/// An exercise of a session by position, the key efforts are kept under ("0:1").
public struct ExerciseRef: Hashable, Sendable, Comparable, Codable, CodingKeyRepresentable, LosslessStringConvertible {
    public let circuit: Int
    public let exercise: Int

    public init(circuit: Int, exercise: Int) {
        self.circuit = circuit
        self.exercise = exercise
    }

    public init?(_ description: String) {
        let parts = description.split(separator: ":")
        guard parts.count == 2, let c = Int(parts[0]), let e = Int(parts[1]) else { return nil }
        self.init(circuit: c, exercise: e)
    }

    public var description: String { "\(circuit):\(exercise)" }

    public var codingKey: any CodingKey { Key(stringValue: description) }

    public init?<T: CodingKey>(codingKey: T) {
        self.init(codingKey.stringValue)
    }

    public static func < (lhs: ExerciseRef, rhs: ExerciseRef) -> Bool {
        (lhs.circuit, lhs.exercise) < (rhs.circuit, rhs.exercise)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let ref = ExerciseRef(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a circuit:exercise key: \(text)")
        }
        self = ref
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}

extension SessionPlan {
    public var timeline: Timeline { Timeline(self) }

    public func exercise(at ref: ExerciseRef) -> ExercisePlan? {
        guard circuits.indices.contains(ref.circuit),
              circuits[ref.circuit].exercises.indices.contains(ref.exercise)
        else { return nil }
        return circuits[ref.circuit].exercises[ref.exercise]
    }

    public func exercise(of step: Timeline.Step) -> ExercisePlan? { exercise(at: step.ref) }
}
