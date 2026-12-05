import Foundation
import Testing
@testable import HubCore

/// Port of `test_the_page_logic_builds_the_session_timeline` (tests/test_guides.py).
@Suite("timeline, estimate, nextWork, draftLog")
struct TimelineTests {
    let session = PlanFixtures.workout

    @Test("3 rounds of 3 exercises with 20 s and 90 s rests, then 2 rounds with no rest set")
    func timelineOrder() {
        let types = Timeline(session).steps.map { step in
            step.kind.rawValue + (step.seconds > 0 ? ":\(step.seconds)" : "")
        }
        #expect(types == [
            "prepare:10",
            "work", "rest:20", "work", "rest:20", "work:40", "round-rest:90",
            "work", "rest:20", "work", "rest:20", "work:40", "round-rest:90",
            "work", "rest:20", "work", "rest:20", "work:40", "circuit-rest:90",
            "work", "work",
        ])
    }

    @Test func draftLogFromFourWorkStepsDone() {
        let timeline = Timeline(session)
        let done = Set(timeline.workIndices.prefix(4))
        let draft = LogDraft(
            session: session,
            timeline: timeline,
            done: done,
            efforts: [ExerciseRef(circuit: 0, exercise: 1): [Effort(round: 1, rpe: 8, note: "ça tire")]]
        )
        #expect(draft.circuits.map(\.roundsDone) == [1, 0])
        #expect(draft.circuits[0].exercises[2].reps == "40 s")
        #expect(draft.circuits[0].exercises[1].efforts == [Effort(round: 1, rpe: 8, note: "ça tire")])
        #expect(draft.circuits[0].exercises[0].efforts.isEmpty)
        #expect(draft.session == "Séance A")
        #expect(draft.circuits.map(\.roundsPlanned) == [3, 2])
    }

    @Test("10 s ready, reps sets at 45 s, the rests between")
    func estimate() {
        #expect(session.estimatedSeconds == 10 + 3 * (90 + 40) + 3 * 40 + 2 * 90 + 90 + 2 * 45)
        #expect(session.estimateLabel == "~" + Formatters.duration(Int((Double(session.estimatedSeconds) / 60).rounded()) * 60))
    }

    @Test func nextWorkAfterPrepareIsTheFirstExercise() {
        let timeline = Timeline(session)
        let next = timeline.nextWork(after: 0)
        #expect(next == 1)
        #expect(timeline[next!]?.exercise == 0)
        #expect(timeline.nextWork(after: timeline.count - 1) == nil)
        #expect(timeline.nextWork(after: -5) == 1)
        #expect(timeline.nextWork(after: .max) == nil && Timeline(steps: []).nextWork(after: -1) == nil)
        #expect(timeline[timeline.count] == nil && timeline[-1] == nil)
    }

    @Test func roundsSetToZeroAfterInitRunOnce() {
        var plan = PlanFixtures.workout
        plan.circuits[0].rounds = 0
        plan.circuits[1].rounds = -2
        let works = Timeline(plan).steps.filter { $0.kind == .work }
        #expect(works.count == 4)
        #expect(!Timeline(plan).steps.contains { $0.kind == .roundRest })
        let draft = LogDraft(session: plan, timeline: Timeline(plan), done: [])
        #expect(draft.circuits.map(\.roundsPlanned) == [1, 1])
        #expect(draft.circuits.map(\.roundsDone) == [0, 0] && !draft.isCompleted)
        #expect(LogDraft.planned(plan).circuits.map(\.roundsDone) == [1, 1])
    }

    @Test func focusIsSafeOutOfRange() {
        #expect(Timeline(steps: []).focus(at: 0) == Timeline.Focus(shown: nil, then: nil, isUpcoming: false))
        let timeline = Timeline(session)
        #expect(timeline.focus(at: 99) == timeline.focus(at: timeline.count - 1))
        #expect(timeline.focus(at: -3) == timeline.focus(at: 0))
    }

    @Test func exerciseRestWinsOverTheCircuitsEvenAtZero() {
        let plan = SessionPlan(name: "S", circuits: [
            CircuitPlan(name: "C", rounds: 1, restBetweenExercises: 30, exercises: [
                ExercisePlan(name: "A", reps: "5", rest: 0),
                ExercisePlan(name: "B", reps: "5", rest: 15),
                ExercisePlan(name: "C", reps: "5"),
                ExercisePlan(name: "D", reps: "5"),
            ]),
        ])
        let rests = Timeline(plan).steps.filter { $0.kind == .rest }.map(\.seconds)
        #expect(rests == [15, 30])
    }

    @Test func restAfterFallsBackToTheRoundRest() {
        let plan = SessionPlan(name: "S", circuits: [
            CircuitPlan(name: "A", rounds: 1, restBetweenRounds: 60, restAfter: 120, exercises: [ExercisePlan(name: "a", reps: "1")]),
            CircuitPlan(name: "B", rounds: 1, restBetweenRounds: 45, exercises: [ExercisePlan(name: "b", reps: "1")]),
            CircuitPlan(name: "C", rounds: 1, exercises: [ExercisePlan(name: "c", reps: "1")]),
        ])
        let circuitRests = Timeline(plan).steps.filter { $0.kind == .circuitRest }.map(\.seconds)
        #expect(circuitRests == [120, 45])
    }

    @Test func emptyCircuitsAndMissingRoundsAreHarmless() {
        let plan = PlanFixtures.decode(#"{"name": "S", "circuits": [{"name": "Vide", "exercises": []}, {"name": "B", "rounds": 0, "exercises": [{"name": "x", "duration": 30}]}]}"#, as: SessionPlan.self)
        let timeline = Timeline(plan)
        #expect(timeline.steps.map(\.kind) == [.prepare, .work])
        #expect(timeline[0]?.circuit == 1)
        #expect(LogDraft.roundsDone(session: plan, timeline: timeline, done: [1]) == [0, 1])
        #expect(Timeline(SessionPlan(name: "rien", circuits: [])).isEmpty)
    }

    @Test func focusShowsTheUpcomingExerciseDuringARest() {
        let timeline = Timeline(session)
        let onWork = timeline.focus(at: 1)
        #expect(onWork == Timeline.Focus(shown: 1, then: 3, isUpcoming: false))
        let onRest = timeline.focus(at: 2)
        #expect(onRest == Timeline.Focus(shown: 3, then: 5, isUpcoming: true))
        let onPrepare = timeline.focus(at: 0)
        #expect(onPrepare.shown == 1 && onPrepare.isUpcoming)
        let last = timeline.focus(at: timeline.count - 1)
        #expect(last.shown == timeline.count - 1 && last.then == nil)
    }

    @Test func progressIsTheShareBehind() {
        let timeline = Timeline(session)
        #expect(timeline.progress(at: 0) == 0)
        #expect(timeline.progress(at: timeline.count) == 1)
        #expect(Timeline(steps: []).progress(at: 3) == 0)
    }

    @Test func phaseLabels() {
        #expect(Timeline.Step.Kind.allCases.map(\.label) == ["Prêt\u{202F}?", "Travail", "Repos", "Fin du tour", "Circuit suivant"])
        #expect(Timeline.Step.Kind.roundRest.isRest && !Timeline.Step.Kind.prepare.isRest)
    }

    @Test func timelineSurvivesACodableRoundTrip() {
        let timeline = Timeline(session)
        let back = PlanFixtures.decode(PlanFixtures.encode(timeline), as: Timeline.self)
        #expect(back == timeline)
        #expect(PlanFixtures.encode(timeline[6]!).contains(#""kind":"round-rest""#))
    }

    @Test func aVeryShortSessionReadsAtLeastAMinute() {
        let plan = SessionPlan(name: "S", circuits: [
            CircuitPlan(name: "C", exercises: [ExercisePlan(name: "Saut", duration: 5)]),
        ])
        #expect(plan.estimatedSeconds == 15)
        #expect(plan.estimateLabel == "~1 min".nbsp)
        #expect(SessionPlan(name: "rien", circuits: []).estimateLabel == "~1 min".nbsp)
    }
}

@Suite("Exercise amount and the ring's reps display")
struct ExerciseDisplayTests {
    @Test func amountReadsLikeTheProgramme() {
        #expect(ExercisePlan(name: "Pompes", reps: "12").amount == "12 répétitions".nbsp)
        #expect(ExercisePlan(name: "Tirage", reps: "1").amount == "1 répétition".nbsp)
        #expect(ExercisePlan(name: "Rowing", reps: "10 par côté").amount == "10 par côté")
        #expect(ExercisePlan(name: "Gainage", duration: 40).amount == "40 s".nbsp)
        #expect(ExercisePlan(name: "Burpees", reps: "12", duration: 90).amount == "12 répétitions".nbsp + " · " + "1 min 30".nbsp)
        #expect(ExercisePlan(name: "Squat", reps: "12", load: "16 kg").amountAndLoad == "12 répétitions".nbsp + " · 16 kg")
        #expect(ExercisePlan(name: "Vide").amountAndLoad == "")
    }

    @Test func plannedRepsFallBackToTheDuration() {
        #expect(ExercisePlan(name: "Gainage", duration: 90).plannedReps == "90 s")
        #expect(!ExercisePlan(name: "Gainage", duration: 90).plannedReps.contains("\u{00A0}"))
        #expect(ExercisePlan(name: "Pompes", reps: "12", duration: 30).plannedReps == "12")
        #expect(ExercisePlan(name: "Rien").plannedReps == "")
    }

    @Test(arguments: [
        ("12", "12", "répétitions", true),
        ("10 par jambe", "10", "par jambe", true),
        ("1", "1", "répétition", true),
        ("max", "max", "", false),
        ("12-15", "12-15", "", false),
        ("8 à 10", "8 à 10", "", false),
        ("2x10", "2x10", "", false),
        ("12 X 3", "12 X 3", "", false),
        ("30 secondes", "30", "secondes", true),
        ("", "Go", "", false),
    ])
    func repsDisplayTakesTheLeadingNumber(reps: String, value: String, unit: String, isCount: Bool) {
        let display = RepsDisplay(reps)
        #expect(display.value == value)
        #expect(display.unit == unit)
        #expect(display.isCount == isCount)
    }

    @Test func repsDecodeFromANumberOrText() {
        let plan = PlanFixtures.upperBody
        #expect(plan.circuits[1].exercises[0].reps == "15")
        #expect(plan.circuits[1].exercises[1].duration == 40)
        #expect(plan.circuits[0].restBetweenExercises == 0)
        #expect(plan.exerciseCount == 4)
        #expect(plan.exercise(at: ExerciseRef(circuit: 1, exercise: 1))?.name == "Gainage")
        #expect(plan.exercise(at: ExerciseRef(circuit: 2, exercise: 0)) == nil)
    }
}
