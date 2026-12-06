import Foundation
import HubCore

// The API's log shapes (`LogCircuit`, `LogIn`, `WorkoutLog`) and the ported logic's
// (`LoggedCircuit`, `LogDraft`, `LogForm`) describe the same JSON; these move between them.

extension LoggedCircuit {
    init(_ stored: LogCircuit) {
        self.init(
            name: stored.name,
            storedRoundsPlanned: stored.roundsPlanned,
            storedRoundsDone: stored.roundsDone,
            exercises: stored.exercises.map(LoggedExercise.init)
        )
    }
}

extension LoggedExercise {
    init(_ stored: LogExercise) {
        self.init(
            name: stored.name,
            reps: stored.reps,
            load: stored.load,
            done: stored.done,
            efforts: stored.efforts.compactMap { effort in
                effort.round.map { Effort(round: $0, rpe: effort.rpe, note: effort.note) }
            }
        )
    }
}

extension LogCircuit {
    init(_ circuit: LoggedCircuit) {
        self.init(
            name: circuit.name,
            roundsDone: circuit.roundsDone,
            roundsPlanned: circuit.roundsPlanned,
            exercises: circuit.exercises.map { exercise in
                LogExercise(
                    name: exercise.name,
                    reps: exercise.reps,
                    load: exercise.load,
                    done: exercise.done,
                    efforts: exercise.efforts.map { LogEffort(round: $0.round, rpe: $0.rpe, note: $0.note) }
                )
            }
        )
    }
}

extension WorkoutLog {
    /// The circuits as the history card and the log form read them, unknown counts kept.
    var loggedCircuits: [LoggedCircuit] { circuits.map(LoggedCircuit.init) }

    var localTimeValue: LocalTime? {
        LocalTime(localTime ?? time) ?? startedAt.map { LocalTime($0, in: timeZone) }
    }

    var timeZone: TimeZone { tz.flatMap(TimeZone.init(identifier:)) ?? .current }

    /// The form of DESIGN §7.6 for this stored log.
    var form: LogForm {
        LogForm(
            session: session,
            day: day,
            time: localTimeValue,
            durationSeconds: durationSeconds,
            feeling: feeling,
            notes: notes,
            circuits: loggedCircuits
        )
    }

    /// How long it lasted: the stored duration, else the span from start to finish.
    var seconds: Int? {
        if let durationSeconds, durationSeconds > 0 { return Int(durationSeconds.rounded()) }
        if let startedAt, let finishedAt, finishedAt > startedAt { return Int(finishedAt.timeIntervalSince(startedAt)) }
        return nil
    }

    /// Sorting key: newest first, by start, then by the day and time it was written for.
    var sortDate: Date { startedAt ?? day.instant(at: localTimeValue ?? .midnight, in: timeZone) }

    /// The log as it will look once the server has it, for an optimistic insert or edit.
    static func optimistic(_ input: LogIn, id: String, guideID: String, guideTitle: String, keeping old: WorkoutLog? = nil) -> WorkoutLog {
        let zone = input.tz.flatMap(TimeZone.init(identifier:)) ?? .current
        let day = input.localDay.flatMap { LocalDay($0) } ?? LocalDay(input.startedAt, in: zone)
        return WorkoutLog(
            id: id,
            guideID: guideID,
            guideTitle: guideTitle,
            source: old?.source ?? input.source,
            session: input.session,
            startedAt: input.startedAt,
            finishedAt: input.finishedAt,
            durationSeconds: input.durationSeconds,
            completed: input.completed,
            feeling: input.feeling,
            notes: input.notes,
            circuits: input.circuits,
            tz: input.tz,
            localDay: input.localDay,
            localTime: input.localTime,
            loggedAt: old?.loggedAt ?? input.startedAt,
            updatedAt: old == nil ? nil : HubClock.now,
            day: day,
            time: input.localTime ?? LocalTime(input.startedAt, in: zone).description
        )
    }
}

extension LogForm {
    /// The body of `POST /guides/{id}/logs` or `PUT /logs/{id}` (DESIGN §7.6): efforts of rounds
    /// no longer done dropped, `completed` when every circuit reached its plan, the phone's own
    /// day, time and time zone.
    func logIn(source: LogSource, timeZone: TimeZone = .current, now: Date = HubClock.now) -> LogIn {
        let final = draft.finalized()
        let start = day.instant(at: time ?? LocalTime(now, in: timeZone), in: timeZone)
        let seconds = minutes.map { Double(min(max($0, 1), 600) * 60) }
        return LogIn(
            source: source,
            session: final.session,
            startedAt: start,
            finishedAt: seconds.map { start.addingTimeInterval($0) },
            durationSeconds: seconds,
            completed: final.isCompleted,
            feeling: feeling?.rawValue,
            notes: String(notes.prefix(LogFormLimits.notes)),
            circuits: final.circuits.map(LogCircuit.init),
            timeZone: timeZone
        )
    }
}

enum LogFormLimits {
    static let notes = 2000
    static let effortNote = 200
    static let reps = 40
    static let load = 60
    static let minutes = 1...600
}
