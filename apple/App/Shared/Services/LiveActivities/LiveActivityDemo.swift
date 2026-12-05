import Foundation
import HubCore
import HubFixtures
import HubIntents

/// Sample activities for screenshots and demos, in mock mode only:
/// `-HubMock 1 -HubLiveActivityDemo work|rest|reps|paused|finished|timers|timers-ringing`, or a
/// workout and a timers sample joined by a comma (`reps,timers`) to see the island split. Built
/// from the fixture programme through the same mapping as the engines' state.
struct LiveActivityDemo {
    var workout: (attributes: WorkoutActivityAttributes, state: WorkoutActivityAttributes.ContentState)?
    var timers: TimersActivityAttributes.ContentState?

    static func requested(arguments: [String] = ProcessInfo.processInfo.arguments, now: Date = .now) -> LiveActivityDemo? {
        guard value(of: "-HubMock", in: arguments) == "1", let names = value(of: "-HubLiveActivityDemo", in: arguments) else {
            return nil
        }
        var demo = LiveActivityDemo()
        for name in names.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if let workout = workout(name, now: now) { demo.workout = workout }
            if let timers = timers(name, now: now) { demo.timers = timers }
        }
        return demo.workout == nil && demo.timers == nil ? nil : demo
    }

    private static func value(of key: String, in arguments: [String]) -> String? {
        guard let i = arguments.firstIndex(of: key), arguments.indices.contains(i + 1) else { return nil }
        return arguments[i + 1]
    }

    /// Séance A of the fixture programme, in its main circuit's second round.
    static func workout(_ name: String, now: Date) -> (attributes: WorkoutActivityAttributes, state: WorkoutActivityAttributes.ContentState)? {
        guard let guide = try? Fixtures.decode(GuideResponse.self, from: "guide-workout").guide,
              let plan = guide.sessions.first
        else { return nil }
        let timeline = plan.timeline
        func step(_ exercise: String, round: Int, kind: Timeline.Step.Kind) -> Int? {
            timeline.steps.indices.first { i in
                let s = timeline.steps[i]
                return s.kind == kind && s.round == round && plan.exercise(of: s)?.name == exercise
            }
        }
        let startedAt = now.addingTimeInterval(-14 * 60)
        func live(at index: Int?, endsIn: TimeInterval? = nil, paused: TimeInterval? = nil) -> WorkoutEngine.Live? {
            guard let index else { return nil }
            return WorkoutEngine.Live(
                guide: guide, session: 0, timeline: timeline, run: RunState(session: 0, index: index, startedAt: startedAt),
                stepEndsAt: endsIn.map { now.addingTimeInterval($0) }, pausedRemaining: paused)
        }

        let chosen: WorkoutEngine.Live?
        var finished = false
        switch name {
        case "work": chosen = live(at: step("Gainage", round: 2, kind: .work), endsIn: 27)
        case "rest": chosen = live(at: step("Rowing haltère", round: 2, kind: .rest), endsIn: 12)
        case "reps": chosen = live(at: step("Pompes", round: 2, kind: .work))
        case "paused": chosen = live(at: step("Gainage", round: 2, kind: .work), paused: 22)
        case "finished":
            chosen = live(at: step("Développé épaules", round: 3, kind: .work))
            finished = true
        default: return nil
        }
        guard let chosen, var state = LiveActivityContent.workout(chosen) else { return nil }
        if finished {
            state = LiveActivityContent.finished(state, startedAt: now.addingTimeInterval(-42 * 60), at: now)
        }
        return (LiveActivityContent.attributes(for: chosen), state)
    }

    static func timers(_ name: String, now: Date) -> TimersActivityAttributes.ContentState? {
        func timer(_ key: String, _ label: String, _ guide: String, total: TimeInterval, left: TimeInterval, paused: Bool = false) -> KitchenTimer {
            var timer = KitchenTimer(key: key, label: label, guide: guide, seconds: total, at: now.addingTimeInterval(left - total))
            if paused { timer.pause(at: now) }
            return timer
        }
        var board: TimerBoard
        switch name {
        case "timers":
            board = TimerBoard(timers: [
                timer("risotto:3", "Cuisson du riz", "Risotto aux champignons", total: 18 * 60, left: 4 * 60 + 12),
                timer("risotto:5", "Parmesan", "Risotto aux champignons", total: 120, left: 95),
                timer("free:a", "Thé", "", total: 300, left: 2 * 60 + 40),
                timer("pain:2", "Four", "Pain maison", total: 40 * 60, left: 31 * 60 + 5),
                timer("free:b", "Œufs", "", total: 6 * 60, left: 6 * 60, paused: true),
            ])
        case "timers-ringing":
            var pasta = timer("pates:2", "Cuisson des pâtes", "Pâtes au pesto", total: 9 * 60, left: 0)
            pasta.done = true
            board = TimerBoard(timers: [
                pasta,
                timer("pates:4", "Sauce", "Pâtes au pesto", total: 6 * 60, left: 3 * 60 + 20),
                timer("free:a", "Thé", "", total: 300, left: 2 * 60 + 40),
            ])
        default:
            return nil
        }
        return LiveActivityContent.timers(board, at: now)
    }
}
