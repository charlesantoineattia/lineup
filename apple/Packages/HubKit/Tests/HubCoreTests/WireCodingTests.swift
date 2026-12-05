import Foundation
import Testing
@testable import HubCore

@Suite("Wire types: either key strategy, the server's nulls, formFromLog")
struct WireCodingTests {
    @Test("The programme reads its 20 s and 90 s rests with a plain decoder and a converting one")
    func planDecodesWithEitherStrategy() throws {
        for (_, decoder) in PlanFixtures.coderPairs {
            let plan = try decoder.decode(SessionPlan.self, from: Data(PlanFixtures.workoutJSON.utf8))
            #expect(plan.circuits[0].restBetweenExercises == 20)
            #expect(plan.circuits[0].restBetweenRounds == 90)
            let rests = Timeline(plan).steps.filter(\.kind.isRest).map(\.seconds)
            #expect(rests.prefix(3) == [20, 20, 90])
            #expect(plan == PlanFixtures.workout)
        }
    }

    @Test("A log goes out with rounds_done and rounds_planned whichever encoder writes it")
    func logEncodesSnakeCaseWithEitherStrategy() throws {
        var log = LogDraft.planned(PlanFixtures.workout)
        log.circuits[0].roundsDone = 2
        log.circuits[0].exercises[1].setEffort(round: 2, rpe: 8, note: "Ça tire")
        for (encoder, decoder) in PlanFixtures.coderPairs {
            let json = String(decoding: try encoder.encode(log), as: UTF8.self)
            #expect(json.contains(#""rounds_done":2"#))
            #expect(json.contains(#""rounds_planned":3"#))
            #expect(!json.contains("roundsDone") && !json.contains("roundsPlanned"))
            #expect(try decoder.decode(LogDraft.self, from: Data(json.utf8)) == log)
        }
        for (encoder, decoder) in PlanFixtures.coderPairs {
            let json = try encoder.encode(PlanFixtures.workout.circuits[0])
            #expect(String(decoding: json, as: UTF8.self).contains(#""rest_between_rounds":90"#))
            #expect(try decoder.decode(CircuitPlan.self, from: json) == PlanFixtures.workout.circuits[0])
        }
    }

    @Test("Null round counts: none done, at least as many planned as done, and at least one")
    func nullRoundsFollowFormFromLog() throws {
        for (_, decoder) in PlanFixtures.coderPairs {
            let log = try decoder.decode(LogDraft.self, from: Data(PlanFixtures.storedLogJSON.utf8))
            #expect(log.session == "Séance A")
            #expect(log.circuits.map(\.roundsDone) == [0, 4, 0])
            #expect(log.circuits.map(\.roundsPlanned) == [3, 4, 1])
            #expect(log.circuits.map(\.roundsFraction) == ["?/3", "4/?", "?/?"])
            #expect(log.circuits[2].exercises.isEmpty)
        }
    }

    @Test("An effort with a null round is left out; an exercise with no done or efforts is done with none")
    func lenientExercisesAndEfforts() throws {
        let log = PlanFixtures.decode(PlanFixtures.storedLogJSON, as: LogDraft.self)
        #expect(log.circuits[0].exercises[0].efforts == [Effort(round: 1, rpe: nil, note: "Douleur")])
        let bare = log.circuits[1].exercises[0]
        #expect(bare == LoggedExercise(name: "Crunchs", reps: "", load: "", done: true, efforts: []))
        let numberReps = PlanFixtures.decode(#"{"name": "Squat", "reps": 15, "done": false}"#, as: LoggedExercise.self)
        #expect(numberReps.reps == "15" && !numberReps.done)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Effort.self, from: Data(#"{"round": null, "rpe": 3}"#.utf8))
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(CircuitPlan.self, from: Data(#"{"name": "A", "rounds": "trois"}"#.utf8))
        }
    }

    @Test func noCircuitsAtAll() {
        let log = PlanFixtures.decode(#"{"session": "Libre"}"#, as: LogDraft.self)
        #expect(log.circuits.isEmpty && log.isCompleted)
    }

    @Test("A tap on a pill makes the count known again")
    func editingAMissingCount() {
        var circuit = PlanFixtures.decode(PlanFixtures.storedLogJSON, as: LogDraft.self).circuits[0]
        circuit.tapRound(2)
        #expect(circuit.roundsDone == 2 && circuit.roundsFraction == "2/3")
        let json = PlanFixtures.encode(circuit)
        #expect(json.contains(#""rounds_done":2"#) && json.contains(#""rounds_planned":3"#))
    }

    @Test("formFromLog: minutes rounded, feeling, notes, the circuits as decoded")
    func formFromAStoredLog() {
        let circuits = PlanFixtures.decode(PlanFixtures.storedLogJSON, as: LogDraft.self).circuits
        let form = LogForm(
            session: "Séance A", day: LocalDay("2026-11-20")!, time: LocalTime("18:05"),
            durationSeconds: 1530, feeling: 4, notes: "Bien.", circuits: circuits
        )
        #expect(form.minutes == 26)
        #expect(form.feeling == .good)
        #expect(form.notes == "Bien.")
        #expect(form.draft.circuits.map(\.roundsPlanned) == [3, 4, 1])
        #expect(form.draft.circuits.map(\.roundsFraction) == ["0/3", "4/4", "0/1"])
        #expect(LogForm.minutes(nil) == nil && LogForm.minutes(0) == nil && LogForm.minutes(89) == 1)
        #expect(LogForm.minutes(20) == nil && LogForm.minutes(30) == 1)
    }

    @Test("A \"4/?\" circuit reads as plain numbers in the form, and a tap keeps them known")
    func unknownPlannedCountThroughTheForm() {
        let stored = PlanFixtures.decode(#"{"name": "B", "rounds_done": 4, "rounds_planned": null, "exercises": []}"#, as: LoggedCircuit.self)
        #expect(stored.roundsFraction == "4/?")
        let form = LogForm(session: "S", day: LocalDay("2026-11-20")!, time: nil, durationSeconds: nil, feeling: nil, notes: "", circuits: [stored])
        var circuit = form.draft.circuits[0]
        #expect(circuit.roundsFraction == "4/4")
        circuit.tapRound(3)
        #expect(circuit.roundsFraction == "3/4" && circuit.isShort)
        let built = LoggedCircuit(name: "B", roundsPlanned: 4, roundsDone: 4, exercises: [])
        #expect(stored == built && stored.hashValue == built.hashValue)
        #expect(PlanFixtures.decode(PlanFixtures.encode(stored), as: LoggedCircuit.self) == stored)
        #expect(LogForm(session: "S", day: form.day, time: nil, durationSeconds: nil, feeling: 0, notes: "", circuits: []).feeling == nil)
    }

    @Test("The same rule from optional counts, as another model type would hand them over")
    func normalisingOptionalCounts() {
        let cases: [(Int?, Int?, Int, Int)] = [
            (nil, nil, 0, 1), (3, nil, 0, 3), (nil, 2, 2, 2), (2, 5, 5, 5), (3, 2, 2, 3), (0, 0, 0, 1), (3, -1, 0, 3),
        ]
        for (planned, done, wantDone, wantPlanned) in cases {
            let circuit = LoggedCircuit(name: "C", storedRoundsPlanned: planned, storedRoundsDone: done, exercises: [])
            #expect(circuit.roundsDone == wantDone && circuit.roundsPlanned == wantPlanned, "\(String(describing: planned)) \(String(describing: done))")
        }
    }

    @Test func addingASessionStartsAsPlanned() {
        let form = LogForm.adding(PlanFixtures.workout, day: LocalDay("2026-11-27")!, time: LocalTime("07:30")!)
        #expect(form.draft == LogDraft.planned(PlanFixtures.workout))
        #expect(form.minutes == nil && form.feeling == nil && form.notes.isEmpty)
    }
}
