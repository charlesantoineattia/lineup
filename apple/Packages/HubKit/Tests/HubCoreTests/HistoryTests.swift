import Foundation
import Testing
@testable import HubCore

/// Port of `test_the_page_helpers_for_the_history` (tests/test_workout_history.py).
@Suite("weekStart, weekDays, startedAt, plannedLog, setEffort, tapRound, finalLog")
struct HistoryTests {
    let session = PlanFixtures.upperBody

    @Test func weekStartIsTheMonday() {
        let days = ["2026-11-25", "2026-11-23", "2026-11-29"].map { LocalDay($0)!.weekStart.description }
        #expect(days == ["2026-11-23", "2026-11-23", "2026-11-23"])
    }

    @Test func weekDaysCrossTheYear() {
        let days = LocalDay("2026-12-28")!.weekDays
        #expect(days.count == 7)
        #expect(days.first?.description == "2026-12-28")
        #expect(days.last?.description == "2027-01-03")
    }

    @Test func startedAtIsTheLocalWallClock() {
        let instant = LocalDay("2026-11-25")!.instant(at: LocalTime("21:05")!, in: PlanFixtures.paris)
        #expect(LocalTime(instant, in: PlanFixtures.paris) == LocalTime("21:05"))
        #expect(instant.ISO8601Format() == "2026-11-25T20:05:00Z")
        let summer = LocalDay("2026-07-01")!.instant(at: LocalTime("08:00")!, in: PlanFixtures.paris)
        #expect(summer.ISO8601Format() == "2026-07-01T06:00:00Z")
    }

    @Test func plannedLogHasEveryRoundDone() {
        let planned = LogDraft.planned(session)
        #expect(planned.circuits.map(\.roundsDone) == [3, 2])
        #expect(planned.circuits[1].exercises[1].reps == "40 s")
        #expect(planned.circuits[0].exercises[0].load == "5 kg")
        #expect(planned.circuits.allSatisfy { $0.exercises.allSatisfy(\.done) })
        #expect(planned.isCompleted)
    }

    @Test func setEffortTrimsSortsAndDropsEmpty() {
        var efforts = [Effort]().setting(round: 2, rpe: 8, note: " Ça tire ")
        efforts = efforts.setting(round: 1, rpe: nil, note: "Douleur")
        let cleared = efforts.setting(round: 2, rpe: nil, note: "  ")
        #expect(efforts == [Effort(round: 1, rpe: nil, note: "Douleur"), Effort(round: 2, rpe: 8, note: "Ça tire")])
        #expect(cleared == [Effort(round: 1, rpe: nil, note: "Douleur")])
        #expect([Effort]().setting(round: 1, rpe: 0, note: nil).isEmpty)
        #expect(efforts.setting(round: 1, rpe: 6, note: "").effort(round: 1) == Effort(round: 1, rpe: 6, note: ""))
    }

    @Test func tapRoundTakesTheLastPillBack() {
        #expect(LoggedCircuit.roundsDone(afterTapping: 3, done: 2) == 3)
        #expect(LoggedCircuit.roundsDone(afterTapping: 3, done: 3) == 2)
        #expect(LoggedCircuit.roundsDone(afterTapping: 1, done: 1) == 0)
        var circuit = LogDraft.planned(session).circuits[0]
        circuit.tapRound(3)
        #expect(circuit.roundsDone == 2 && circuit.isShort)
        circuit.tapRound(7)
        #expect(circuit.roundsDone == 2)
        circuit.roundsDone = 0
        circuit.tapRound(0)
        #expect(circuit.roundsDone == 0)
        circuit.tapRound(-1)
        #expect(circuit.roundsDone == 0)
    }

    @Test func finalLogDropsEffortsOfRoundsNoLongerDone() {
        var planned = LogDraft.planned(session)
        planned.circuits[0].roundsDone = 1
        planned.circuits[0].exercises[0].efforts = [
            Effort(round: 1, rpe: nil, note: "Douleur"),
            Effort(round: 2, rpe: 8, note: "Ça tire"),
        ]
        let final = planned.finalized()
        #expect(!final.isCompleted)
        #expect(final.circuits[0].exercises[0].efforts == [Effort(round: 1, rpe: nil, note: "Douleur")])
        #expect(planned.circuits[0].exercises[0].efforts.count == 2)
    }

    @Test func aLogEncodesAsTheAPIsLogInCircuits() {
        var log = LogDraft.planned(session)
        log.circuits[1].exercises[0].setEffort(round: 1, rpe: 7, note: nil)
        let json = PlanFixtures.encode(log.circuits[1])
        #expect(json.contains(#""rounds_done":2"#))
        #expect(json.contains(#""rounds_planned":2"#))
        #expect(json.contains(#"{"note":"","round":1,"rpe":7}"#))
        let rpeNull = PlanFixtures.encode(Effort(round: 2, note: "Douleur"))
        #expect(rpeNull == #"{"note":"Douleur","round":2,"rpe":null}"#)
        let back = PlanFixtures.decode(PlanFixtures.encode(log), as: LogDraft.self)
        #expect(back == log)
        #expect(log.effortsByExercise == [ExerciseRef(circuit: 1, exercise: 0): [Effort(round: 1, rpe: 7)]])
    }
}
