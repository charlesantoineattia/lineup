#if DEBUG
import HubCore
import HubDesign
import SwiftUI

/// Screenshots from the command line, in debug builds on the mock only: `-HubSportScreen
/// <screen>` opens one of the Sport screens, or one of their states, from the Sport home, since
/// nothing can tap (ARCHITECTURE §9.2). It stands in until the shell's `-HubRoute` reaches these
/// routes, and is then deleted.
///
/// Screens: `programme`, `programme-resume`, `programme-resume-dialog`, `exercise`, `history`,
/// `history-day`, `history-queued`, `history-undo`, `history-delete-failed` (with `-HubMockFail
/// "DELETE /logs/*=503"`), `log-new`, `log-edit`, `log-edit-error`, `log-discard`,
/// `log-effort`, `log-waiting`.
struct SportScreenshotLaunch: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(GuidesStore.self) private var guides
    @Environment(LogsStore.self) private var logs
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
        content.task {
            guard model.mode.isMock, !SportScreenshots.started, let screen = UserDefaults.standard.string(forKey: "HubSportScreen") else { return }
            SportScreenshots.started = true
            SportScreenshots.screen = screen
            await open(screen)
        }
    }

    private func open(_ screen: String) async {
        let today = HubClock.today(in: .current)
        await guides.refresh()
        await logs.refresh(week: today)
        let programme = guides.workouts?.first?.id ?? ""
        await guides.load(guide: programme)
        let actions = SportLogActions(logs: logs, guides: guides, toasts: toasts)
        switch screen {
        case "programme":
            router.open(.sport(.programme(guideID: programme)))
        case "programme-resume", "programme-resume-dialog":
            let now = HubClock.now
            let run = RunState(session: 0, index: 4, done: [0, 1, 2], startedAt: now.addingTimeInterval(-1200), updated: now.addingTimeInterval(-720))
            await guides.saveRunForScreenshots(run, for: programme)
            router.open(.sport(.programme(guideID: programme)))
        case "exercise":
            router.open(.sport(.programme(guideID: programme)))
        case "history":
            router.open(.sport(.history(day: nil, week: true)))
        case "history-day":
            let day = logs.logs(inWeekOf: today)?.first?.day ?? today
            router.open(.sport(.history(day: day, week: false)))
        case "history-queued":
            router.open(.sport(.history(day: nil, week: true)))
            try? await Task.sleep(for: .seconds(2))
            if let guide = guides.guide(programme), let session = guide.sessions.last {
                var form = LogForm.adding(session, day: today, time: LocalTime(HubClock.now))
                form.minutes = 20
                logs.showQueuedForScreenshots(form.logIn(source: .later), guideID: programme, guideTitle: guide.title)
            }
        case "history-undo", "history-delete-failed":
            router.open(.sport(.history(day: nil, week: true)))
            try? await Task.sleep(for: .seconds(2))
            if let log = logs.logs(inWeekOf: today)?.first { actions.delete(log) }
        case "log-new":
            router.open(.sport(.newLog(guideID: nil)))
        case "log-edit", "log-edit-error", "log-discard", "log-effort":
            if let id = logs.logs(inWeekOf: today)?.first?.id ?? logs.allLogs.first?.id {
                router.open(.sport(.editLog(id: id)))
            }
        case "log-waiting":
            if let guide = guides.guide(programme), let session = guide.sessions.first {
                let form = LogForm.adding(session, day: today, time: LocalTime(HubClock.now))
                logs.showQueuedForScreenshots(form.logIn(source: .later), guideID: programme, guideTitle: guide.title)
                if let id = logs.allLogs.first(where: { logs.isWaitingToBeCreated($0.id) })?.id {
                    router.open(.sport(.editLog(id: id)))
                }
            }
        default:
            break
        }
    }

    static func exerciseWithImage(_ guide: Guide) -> ExerciseRef? {
        guard let session = guide.sessions.first else { return nil }
        for (c, circuit) in session.circuits.enumerated() {
            if let e = circuit.exercises.firstIndex(where: { $0.imageName != nil }) {
                return ExerciseRef(circuit: c, exercise: e)
            }
        }
        return nil
    }
}

/// The states a screen puts itself in for the screenshot asked at launch.
@MainActor
enum SportScreenshots {
    static var started = false
    static var screen: String?

    static func programmeAppeared(guideID: String, guides: GuidesStore, ask: (Int) -> Void, open: (Int, ExerciseRef) -> Void) async {
        guard let current = screen, ["programme-resume-dialog", "exercise"].contains(current) else { return }
        // A programme the panes replace while it waits (the split settling) leaves it to the next.
        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled, screen == current else { return }
        screen = nil
        if current == "exercise" {
            open(0, guides.guide(guideID).flatMap(SportScreenshotLaunch.exerciseWithImage) ?? ExerciseRef(circuit: 0, exercise: 0))
        } else {
            ask(1)
        }
    }

    static func formAppeared(model: LogFormModel, effort: (EffortTarget) -> Void, discard: () -> Void) {
        guard let current = screen, model.phase == .ready else { return }
        switch current {
        case "log-edit-error":
            model.fieldErrors = ["local_time": SportCopy.string("sport.screenshot.invalid-time")]
        case "log-discard":
            model.form.notes = SportCopy.string("sport.screenshot.changed-notes")
            discard()
        case "log-effort":
            if let c = model.form.draft.circuits.indices.first(where: { model.form.draft.circuits[$0].roundsDone > 0 }),
               let e = model.form.draft.circuits[c].exercises.indices.first {
                effort(EffortTarget(circuit: c, exercise: e, round: 1, name: model.form.draft.circuits[c].exercises[e].name))
            }
        default:
            return
        }
        screen = nil
    }
}
#endif
