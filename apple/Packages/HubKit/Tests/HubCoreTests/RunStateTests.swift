import Foundation
import Testing
@testable import HubCore

@Suite("A saved run: 6 h resume, efforts, the À noter queue")
struct RunStateTests {
    let session = PlanFixtures.workout
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func resumableForSixHoursAfterTheLastStep() {
        var run = RunState(session: 0, startedAt: start)
        run.move(to: 4, at: start.addingTimeInterval(1800))
        #expect(run.isResumable(at: start.addingTimeInterval(1800 + 6 * 3600 - 1)))
        #expect(!run.isResumable(at: start.addingTimeInterval(1800 + 6 * 3600)))
        #expect(run.resumes(session: 0, at: start.addingTimeInterval(3600)))
        #expect(!run.resumes(session: 1, at: start.addingTimeInterval(3600)))
    }

    @Test("Resuming after the programme was shortened: index clamped, steps and efforts past the end dropped")
    func resumedFitsTheCurrentProgramme() {
        let full = Timeline(session)
        var run = RunState(session: 1, index: 19, done: [1, 3, 5, 7, 19, 20], startedAt: start)
        run.rate(ExerciseRef(circuit: 0, exercise: 1), round: 1, rpe: 6, note: nil, at: start)
        run.rate(ExerciseRef(circuit: 1, exercise: 0), round: 1, rpe: 8, note: nil, at: start)
        let now = start.addingTimeInterval(600)
        #expect(full.count == 21)

        var short = PlanFixtures.workout
        short.circuits.removeLast()
        short.circuits[0].rounds = 1
        let timeline = Timeline(short)
        let resumed = run.resumed(in: timeline, sessionCount: 2, at: now)
        #expect(resumed?.index == timeline.count - 1)
        #expect(resumed?.done == [1, 3, 5])
        #expect(resumed?.efforts.keys.sorted() == [ExerciseRef(circuit: 0, exercise: 1)])
        #expect(resumed?.startedAt == start)
        #expect(timeline.focus(at: resumed!.index).shown == timeline.count - 1)

        #expect(run.resumed(in: full, sessionCount: 1, at: now) == nil)
        #expect(run.resumed(in: full, sessionCount: 2, at: start.addingTimeInterval(RunState.lifetime)) == nil)
        #expect(run.resumed(in: Timeline(steps: []), sessionCount: 2, at: now) == nil)
        #expect(RunState(session: 0, index: -4, startedAt: start).resumed(in: full, sessionCount: 1, at: now)?.index == 0)
        #expect(run.resumed(in: full, sessionCount: 2, at: now) == run)
    }

    @Test func savedRunReadsWithEitherKeyStrategy() throws {
        var run = RunState(session: 0, index: 3, done: [1, 3], startedAt: start)
        run.rate(ExerciseRef(circuit: 0, exercise: 1), round: 2, rpe: 6, note: nil, at: start)
        for (encoder, decoder) in PlanFixtures.coderPairs {
            let data = try encoder.encode(run)
            #expect(String(decoding: data, as: UTF8.self).contains(#""started_at""#))
            #expect(try decoder.decode(RunState.self, from: data) == run)
        }
    }

    @Test func unratedRoundsQueueForTheBilan() {
        let timeline = Timeline(session)
        var run = RunState(session: 0, startedAt: start)
        for index in timeline.workIndices.prefix(4) {
            run.markDone(index, at: start)
        }
        run.rate(ExerciseRef(circuit: 0, exercise: 1), round: 1, rpe: 7, note: nil, at: start)
        let pending = run.unrated(in: timeline)
        #expect(pending.map(\.step) == [1, 5, 7])
        #expect(pending.map(\.round) == [1, 1, 2])
        #expect(pending[1].ref == ExerciseRef(circuit: 0, exercise: 2))

        run.rate(ExerciseRef(circuit: 0, exercise: 1), round: 1, rpe: nil, note: " ", at: start)
        #expect(run.efforts.isEmpty)
        #expect(run.unrated(in: timeline).count == 4)
    }

    @Test func theDraftCarriesTheRunsEfforts() {
        let timeline = Timeline(session)
        var run = RunState(session: 0, startedAt: start)
        for index in timeline.workIndices.prefix(3) {
            run.markDone(index, at: start)
        }
        run.rate(ExerciseRef(circuit: 0, exercise: 2), round: 1, rpe: 9, note: "Ça tire", at: start)
        let draft = run.draft(for: session, timeline: timeline)
        #expect(draft.circuits.map(\.roundsDone) == [1, 0])
        #expect(draft.circuits[0].exercises[2].efforts == [Effort(round: 1, rpe: 9, note: "Ça tire")])
    }

    @Test func savedRunEncodesItsEffortsByCircuitAndExercise() {
        var run = RunState(session: 0, index: 3, done: [1], startedAt: start)
        run.rate(ExerciseRef(circuit: 0, exercise: 1), round: 2, rpe: 6, note: nil, at: start)
        let json = PlanFixtures.encode(run)
        #expect(json.contains(#""efforts":{"0:1":[{"note":"","round":2,"rpe":6}]}"#))
        let back = PlanFixtures.decode(json, as: RunState.self)
        #expect(back == run)
        #expect(ExerciseRef("3:2") == ExerciseRef(circuit: 3, exercise: 2))
        #expect(ExerciseRef("3") == nil)
    }
}
