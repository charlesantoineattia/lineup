import Foundation
import HubAPI
import HubCore
import HubStore
import Observation

/// The Bilan's form (DESIGN §7.4): the run's draft (rounds as done, the plan's reps and loads,
/// the efforts given during the run), the overall feeling and the notes, and how it is sent.
/// It lives as long as the Bilan, so folding the Duo keeps what was typed.
@Observable @MainActor
final class BilanModel {
    enum Phase: Equatable {
        case editing
        case saving
        case failed(APIError)
    }

    /// A round done and not rated yet: the "À noter" queue.
    struct Pending: Hashable, Identifiable {
        let circuit: Int
        let exercise: Int
        let round: Int
        var id: String { "\(circuit):\(exercise):\(round)" }
        var ref: ExerciseRef { ExerciseRef(circuit: circuit, exercise: exercise) }
    }

    static let notesLimit = 2000
    static let repsLimit = 40
    static let loadLimit = 60

    let finished: WorkoutEngine.Finished
    var draft: LogDraft
    var feeling: Feeling?
    var notes = "" {
        didSet { if notes.count > Self.notesLimit { notes = String(notes.prefix(Self.notesLimit)) } }
    }
    private(set) var phase: Phase = .editing
    /// One key for every attempt, so a retry after a lost answer never logs the session twice.
    let idempotencyKey = UUID().uuidString.lowercased()

    init(finished: WorkoutEngine.Finished) {
        self.finished = finished
        if let plan = finished.plan {
            draft = finished.run.draft(for: plan, timeline: finished.timeline)
        } else {
            draft = LogDraft(session: "", circuits: [])
        }
        if finished.outcome == .stopped { untickNeverDone() }
    }

    /// A stopped run: an exercise that was not done in any round starts unticked.
    private func untickNeverDone() {
        let doneRefs = Set(finished.timeline.steps.enumerated().compactMap { i, step in
            step.kind == .work && finished.run.done.contains(i) ? step.ref : nil
        })
        for c in draft.circuits.indices {
            for e in draft.circuits[c].exercises.indices where !doneRefs.contains(ExerciseRef(circuit: c, exercise: e)) {
                draft.circuits[c].exercises[e].done = false
            }
        }
    }

    /// Ratings given in rounds the circuit's "Tours faits" does not count: they are dropped on
    /// save, so the Bilan says it (DESIGN §7.3, "nothing is lost silently").
    func hasUncountedRatings(circuit c: Int) -> Bool {
        guard draft.circuits.indices.contains(c) else { return false }
        let circuit = draft.circuits[c]
        return circuit.exercises.contains { exercise in
            exercise.done && exercise.efforts.contains { $0.round > circuit.roundsDone }
        }
    }

    var duration: TimeInterval { max(0, finished.finishedAt.timeIntervalSince(finished.run.startedAt)) }

    var pending: [Pending] {
        var list: [Pending] = []
        for (c, circuit) in draft.circuits.enumerated() where circuit.roundsDone > 0 {
            for round in 1...circuit.roundsDone {
                for (e, exercise) in circuit.exercises.enumerated() where exercise.done {
                    if exercise.efforts.effort(round: round) == nil {
                        list.append(Pending(circuit: c, exercise: e, round: round))
                    }
                }
            }
        }
        return list
    }

    func effort(circuit: Int, exercise: Int, round: Int) -> Effort? {
        guard draft.circuits.indices.contains(circuit), draft.circuits[circuit].exercises.indices.contains(exercise) else { return nil }
        return draft.circuits[circuit].exercises[exercise].efforts.effort(round: round)
    }

    func rate(circuit: Int, exercise: Int, round: Int, rpe: Int?, note: String) {
        guard draft.circuits.indices.contains(circuit), draft.circuits[circuit].exercises.indices.contains(exercise) else { return }
        draft.circuits[circuit].exercises[exercise].setEffort(round: round, rpe: rpe, note: note)
    }

    func setReps(_ text: String, circuit: Int, exercise: Int) {
        draft.circuits[circuit].exercises[exercise].reps = String(text.prefix(Self.repsLimit))
    }

    func setLoad(_ text: String, circuit: Int, exercise: Int) {
        draft.circuits[circuit].exercises[exercise].load = String(text.prefix(Self.loadLimit))
    }

    /// The log sent: rounds no longer done lose their efforts, `completed` is true when every
    /// circuit reached its planned rounds, and the phone's day, time and time zone go with it.
    func logIn(timeZone: TimeZone = .current) -> LogIn {
        let final = draft.finalized()
        return LogIn(
            source: .timer,
            session: final.session,
            startedAt: finished.run.startedAt,
            finishedAt: finished.finishedAt,
            durationSeconds: duration.rounded(),
            completed: final.isCompleted,
            feeling: feeling?.rawValue,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            circuits: final.circuits.map { circuit in
                LogCircuit(
                    name: circuit.name,
                    roundsDone: circuit.roundsDone,
                    roundsPlanned: circuit.roundsPlanned,
                    exercises: circuit.exercises.map { exercise in
                        LogExercise(
                            name: exercise.name,
                            reps: exercise.reps,
                            load: exercise.load,
                            done: exercise.done,
                            efforts: exercise.efforts.map { LogEffort(round: $0.round, rpe: $0.rpe, note: $0.note) })
                    })
            },
            timeZone: timeZone)
    }

    enum SaveResult {
        case sent
        case queued
        case failed
    }

    /// `POST /guides/{id}/logs`, or the outbox when the hub cannot be reached.
    func save(with repository: Repository) async -> SaveResult {
        guard phase != .saving else { return .failed }
        phase = .saving
        let endpoint = Routes.Guides.addLog(guide: finished.guide.id, logIn(), idempotencyKey: idempotencyKey)
        let day = LocalDay(finished.run.startedAt, in: .current)
        let label = RunnerCopy.string("bilan.outbox.label \(Formatters.dayAndMonth(day))")
        do {
            switch try await repository.send(endpoint, label: label) {
            case .sent:
                phase = .editing
                return .sent
            case .queued:
                phase = .editing
                return .queued
            }
        } catch {
            phase = .failed(error)
            return .failed
        }
    }
}
