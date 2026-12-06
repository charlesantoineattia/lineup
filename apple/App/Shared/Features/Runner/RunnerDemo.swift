import Foundation
import HubCore
import HubStore

/// Mock-mode states of the runner for screenshots, previews and the Mac snapshots, since
/// nothing can tap during a command-line run (ARCHITECTURE §9.2). Read only under `-HubMock 1`:
/// - `-HubRunnerStep <n>`: the run moved to step `n`, every work step before it done and most
///   of them rated, so the effort bar shows after a work step.
/// - `-HubRunnerFinish completed|stopped`: then ended, so the Bilan shows.
/// - `-HubRunnerPause 1`: the countdown paused.
/// - `-HubRunnerSheet effort|outline|exercise|end`: that sheet (or the "Fin" dialog) open over
///   the runner.
/// - `-HubRunnerSave 1`: the Bilan saves as soon as it shows (with `-HubMockScenario offline`
///   or `-HubMockFail "POST /guides/*=…"` for the queued and failed saves).
enum RunnerDemo {
    static var sheet: String? { UserDefaults.standard.string(forKey: "HubRunnerSheet") }
    static var savesAtOnce: Bool { UserDefaults.standard.bool(forKey: "HubRunnerSave") }

    enum Finish: String {
        case completed
        case stopped
    }

    @MainActor
    static func applyLaunchArguments(to engine: WorkoutEngine, guide: Guide, session: Int, defaults: UserDefaults = .standard) {
        let step = defaults.string(forKey: "HubRunnerStep").flatMap(Int.init)
        let finish = defaults.string(forKey: "HubRunnerFinish").flatMap(Finish.init(rawValue:))
        guard step != nil || finish != nil else { return }
        startAWhileAgo(engine, guide: guide, session: session)
        advance(engine, to: step ?? .max, finish: finish)
        if defaults.bool(forKey: "HubRunnerPause") { engine.pause() }
    }

    /// The same states for previews and snapshots, on the model's fixtures.
    @MainActor
    static func prepare(model: AppModel, guideID: String, session: Int = 0, step: Int, finish: Finish? = nil, paused: Bool = false) async {
        await model.guides.load(guide: guideID)
        guard let guide = model.guides.guides[guideID]?.value?.guide else { return }
        startAWhileAgo(model.workout, guide: guide, session: session)
        advance(model.workout, to: step, finish: finish)
        if paused { model.workout.pause() }
    }

    /// Started 38 minutes ago, so the Bilan's duration reads like a real session.
    @MainActor
    private static func startAWhileAgo(_ engine: WorkoutEngine, guide: Guide, session: Int) {
        let clock = engine.now
        engine.now = { clock().addingTimeInterval(-38 * 60) }
        engine.start(guide: guide, session: session)
        engine.now = clock
    }

    @MainActor
    private static func advance(_ engine: WorkoutEngine, to step: Int, finish: Finish?) {
        guard let timeline = engine.live?.timeline else { return }
        let target = min(step, timeline.count - 1)
        var workCount = 0
        while let live = engine.live, live.run.index < target {
            let index = live.run.index
            if let current = live.timeline[index], current.kind == .work {
                workCount += 1
                engine.next()
                if workCount % 4 != 0 || index == target - 1 {
                    engine.rate(current.ref, round: current.round, rpe: 4 + (workCount * 3) % 6, note: workCount == 2 ? "Ça tire" : "")
                }
            } else {
                engine.skip()
            }
        }
        if let live = engine.live, let last = live.timeline[live.run.index], step == .max, last.kind == .work {
            engine.next()
        }
        switch finish {
        case .completed?:
            if engine.live != nil { engine.finish() }
        case .stopped?:
            engine.finish()
        case nil:
            break
        }
    }
}
