import HubAPI
import HubCore
import HubDesign
import HubStore
import SwiftUI

/// The workout runner and its Bilan, a full-screen cover on iPhone and a window on Mac (DESIGN
/// §7.3, §7.4). Always dark. It finds the programme, hands the session to `WorkoutEngine`, shows
/// the runner while the run lives and pushes the Bilan once it ends.
struct RunnerRootView: View {
    let route: RunnerRoute

    @Environment(AppModel.self) private var model
    @Environment(GuidesStore.self) private var guides
    @Environment(WorkoutEngine.self) private var engine
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var resolvedID: String?
    @State private var lastLive: WorkoutEngine.Live?
    @State private var prepared = false

    var body: some View {
        content
            .environment(\.colorScheme, .dark)
            .environment(\.hubImageLoader, imageLoader)
            .preferredColorScheme(.dark)
            .task(id: route) { await prepare() }
            .onChange(of: engine.live) { _, live in
                if let live { lastLive = live }
            }
    }

    @ViewBuilder private var content: some View {
        switch route {
        case .workout(_, let session):
            if let live = engine.live, live.guide.id == guideID, live.session == session {
                runner(live)
            } else if let live = engine.live, prepared {
                // One run at a time: the one in progress is shown until it ends with its Bilan.
                runner(live)
            } else if let finished = finishedHere(session: session), let live = lastLive {
                // The Bilan is pushed over the runner as it was at the end.
                RunnerScreen(live: live, frozen: true, close: close)
                    .navigationDestination(isPresented: .constant(true)) {
                        BilanScreen(finished: finished, close: close)
                    }
            } else if let finished = finishedHere(session: session) {
                BilanScreen(finished: finished, close: close)
            } else {
                RunnerStatusView(state: status, close: close, retry: { Task { await prepare(force: true) } })
            }
        case .bilan(_, let session):
            if let finished = finishedHere(session: session) {
                BilanScreen(finished: finished, close: close)
            } else {
                RunnerStatusView(state: prepared ? .nothingToRate : status, close: close, retry: { Task { await prepare(force: true) } })
            }
        }
    }

    private func runner(_ live: WorkoutEngine.Live) -> some View {
        RunnerScreen(live: live, frozen: false, close: close)
    }

    // MARK: Resolving the programme

    private var guideID: String? {
        switch route {
        case .workout(let id, _), .bilan(let id, _): id.isEmpty ? resolvedID : id
        }
    }

    private var sessionIndex: Int {
        switch route {
        case .workout(_, let session), .bilan(_, let session): session
        }
    }

    private func finishedHere(session: Int) -> WorkoutEngine.Finished? {
        guard let finished = engine.finished else { return nil }
        if finished.guide.id == guideID, finished.session == session { return finished }
        if let lastLive, lastLive.guide.id == finished.guide.id, lastLive.session == finished.session { return finished }
        return nil
    }

    private var guideState: Loadable<GuideResponse> {
        guideID.flatMap { guides.guides[$0] } ?? .empty
    }

    private var status: RunnerStatusView.State {
        if guideID == nil {
            if let error = guides.state.error { return .failed(error) }
            if let list = guides.state.value, !list.guides.contains(where: { $0.kind == .workout }) { return .noProgramme }
            return .loading
        }
        switch guideState {
        case .empty, .cached, .fresh:
            if let guide = guideState.value?.guide, !guide.sessions.indices.contains(sessionIndex) { return .missingSession }
            return .loading
        case .failed(let error, let value):
            if let guide = value?.guide, !guide.sessions.indices.contains(sessionIndex) { return .missingSession }
            return value == nil ? .failed(error) : .loading
        }
    }

    private func prepare(force: Bool = false) async {
        if guideID == nil {
            await guides.refresh()
            resolvedID = guides.state.value?.guides.first { $0.kind == .workout }?.id
        }
        guard let id = guideID else { return }
        if guides.guides[id]?.value == nil || force {
            await guides.load(guide: id)
        }
        guard let guide = guides.guides[id]?.value?.guide, guide.sessions.indices.contains(sessionIndex) else { return }
        let stores = model.repository.stores
        await engine.attach(audio: model.audio, speech: model.speech, haptics: model.haptics, preferences: stores.preferences)
        switch route {
        case .workout:
            await engine.open(guide: guide, session: sessionIndex)
            if case .mock = model.mode, !prepared {
                RunnerDemo.applyLaunchArguments(to: engine, guide: guide, session: sessionIndex)
            }
        case .bilan:
            await engine.restoreFinished(guide: guide, session: sessionIndex)
        }
        if let live = engine.live { lastLive = live }
        prepared = true
    }

    private var imageLoader: HubImageLoader {
        let images = model.images
        return HubImageLoader { name in try await images.data(for: name, kind: .guide) }
    }

    private func close() {
        if router.cover != nil {
            router.dismiss()
        } else {
            dismiss()
        }
    }
}

#Preview("Runner") {
    NavigationStack { RunnerRootView(route: .workout(guideID: "programme-haut-du-corps", session: 0)) }
        .previewEnvironment()
}

#Preview("Bilan") {
    let model = AppModel.preview()
    NavigationStack { RunnerRootView(route: .workout(guideID: "programme-haut-du-corps", session: 0)) }
        .previewEnvironment(model)
        .task { await RunnerDemo.prepare(model: model, guideID: "programme-haut-du-corps", step: .max, finish: .completed) }
}
