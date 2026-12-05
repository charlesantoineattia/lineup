import HubCore
import HubDesign
import HubStore
import SwiftUI

/// Sport home, programme, exercise sheet, Historique, log form (DESIGN §7.2, §7.5, §7.6).
struct SportRootView: View {
    let route: SportRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        content
            .environment(\.hubImageLoader, imageLoader)
            .tint(Color.hub.tint)
    }

    @ViewBuilder private var content: some View {
        switch route {
        case .home:
            #if DEBUG && os(iOS)
            if let panes = SportDemoPanes.Kind.requested(in: model) {
                // Over the placeholder shell's stack, which would keep the panes from splitting.
                Color.hubGroupedBackground
                    .fullScreenCover(isPresented: .constant(true)) {
                        SportDemoPanes(kind: panes)
                            .environment(\.hubImageLoader, imageLoader)
                            .tint(Color.hub.tint)
                    }
            } else {
                SportHomeView().modifier(SportScreenshotLaunch())
            }
            #elseif DEBUG
            SportHomeView().modifier(SportScreenshotLaunch())
            #else
            SportHomeView()
            #endif
        case .programme(let id):
            ProgrammeView(guideID: id)
        case .exercise(let id, let session, let exercise):
            ExerciseSheet(guideID: id, session: session, ref: exercise)
        case .history(let day, let week):
            HistoryView(day: day, week: week)
        case .newLog(let id):
            LogFormView(mode: .new(guideID: id))
        case .editLog(let id):
            LogFormView(mode: .edit(logID: id))
        }
    }

    private var imageLoader: HubImageLoader {
        let images = model.images
        return HubImageLoader { name in try await images.data(for: name, kind: .guide) }
    }
}

/// The Sport home and its detail (a programme, or Historique) side by side when the system gives
/// two panes, the detail pushed otherwise (DESIGN §19.3, §19.4). For the shell to host as the
/// root of a tab's stack with the selection it owns; pushed on a stack, `.home` keeps pushing
/// `Route.sport(…)` instead, since a stack cannot hold another.
struct SportPanes: View {
    @Binding var selection: SportRoute?

    var body: some View {
        AdaptivePanes(selection: $selection) {
            SportHomeView(selection: $selection)
        } detail: { route in
            Group {
                switch route {
                case .programme(let id): ProgrammeView(guideID: id)
                case .history(let day, let week): HistoryView(day: day, week: week)
                default: EmptyState.nothingSelected
                }
            }
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
    }
}

/// Historique with the selected log's form beside the week (DESIGN §19.4), for the shell to host
/// like `SportPanes`. Single pane, a card opens the form as a sheet, as on any iPhone.
struct HistoryPanes: View {
    let day: LocalDay?
    let week: Bool
    @Binding var selection: String?

    var body: some View {
        AdaptivePanes(selection: $selection) {
            HistoryView(day: day, week: week, selection: $selection)
        } detail: { id in
            // A new id is a new form: the draft of the previous log must not carry over.
            LogFormView(mode: .edit(logID: id)) { selection = nil }
                .id(id)
        }
    }
}

#if DEBUG && os(iOS)
/// Mock mode only, until the shell hosts the panes with the router's selection: `-HubSportPanes
/// home` mounts `SportPanes` (with `-HubSportScreen programme`, `exercise`,
/// `programme-resume-dialog` or `history` selecting into the detail), `-HubSportPanes history`
/// mounts `HistoryPanes` with the week's first log selected. For screenshots; deleted with
/// `SportScreenshotLaunch`.
struct SportDemoPanes: View {
    enum Kind: String {
        case home
        case history

        @MainActor
        static func requested(in model: AppModel) -> Kind? {
            guard model.mode.isMock else { return nil }
            return UserDefaults.standard.string(forKey: "HubSportPanes").flatMap(Kind.init(rawValue:))
        }
    }

    let kind: Kind
    @Environment(GuidesStore.self) private var guides
    @Environment(LogsStore.self) private var logs
    @State private var sport: SportRoute?
    @State private var log: String?
    @State private var started = false

    var body: some View {
        Group {
            switch kind {
            case .home: SportPanes(selection: $sport)
            case .history: HistoryPanes(day: nil, week: true, selection: $log)
            }
        }
        .task {
            guard !started else { return }
            started = true
            let screen = UserDefaults.standard.string(forKey: "HubSportScreen")
            SportScreenshots.started = true
            SportScreenshots.screen = screen
            let today = HubClock.today(in: .current)
            await guides.refresh()
            await logs.refresh(week: today)
            // Selecting before an unfold settles mounts the detail twice (pushed and beside):
            // the copy that wins the screenshot hook may be the one the split then drops.
            try? await Task.sleep(for: .seconds(3))
            switch kind {
            case .home:
                if screen == "history" {
                    sport = .history(day: nil, week: true)
                } else if screen != nil, let id = guides.workouts?.first?.id {
                    sport = .programme(guideID: id)
                }
            case .history:
                log = logs.logs(inWeekOf: today)?.first?.id
            }
        }
    }
}
#endif

#Preview("Sport") {
    NavigationStack { SportRootView(route: .home) }
        .previewEnvironment()
}

#Preview("Sport, dark") {
    NavigationStack { SportRootView(route: .home) }
        .previewEnvironment()
        .preferredColorScheme(.dark)
}
