import HubCore
import HubDesign
import HubStore
import SwiftUI

/// A workout programme (DESIGN §7.2): its sessions as cards, each circuit and exercise, a way
/// back into a run in progress, and the latest sessions done.
struct ProgrammeView: View {
    let guideID: String
    @Environment(GuidesStore.self) private var guides
    @Environment(LogsStore.self) private var logs
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(WorkoutEngine.self) private var workout
    @Environment(\.scenePhase) private var scenePhase
    @State private var askedSession: Int?
    /// The exercise sheet, beside the programme (DESIGN §19.2 rule 8); `Route.sport(.exercise)`
    /// stays for deep links.
    @State private var exercise: ExerciseShown?
    @State private var measured = MeasuredWidth()
    private var width: CGFloat { measured.value }

    /// `exercise` opens with that exercise's sheet up (the Mac snapshots).
    init(guideID: String, exercise: (session: Int, ref: ExerciseRef)? = nil) {
        self.guideID = guideID
        _exercise = State(initialValue: exercise.map { ExerciseShown(session: $0.session, ref: $0.ref) })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.section) {
                SportStatusBanner(error: guide == nil ? nil : state.error, dataFrom: guides.guideFetchedAt[guideID]) { reload() }
                switch (guide, state) {
                case (let guide?, _):
                    loaded(guide)
                case (nil, .failed(let error, _)) where error.isConnectivity:
                    EmptyState.offline { reload() }
                case (nil, .failed(let error, _)):
                    SportErrorState(error: error) { reload() }
                default:
                    VStack(spacing: Spacing.m) { SportSkeleton(rows: 5) }
                }
            }
            .sportFeedMargins()
            .frame(maxWidth: SportMetrics.feedMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .measuresWidth($measured)
        .sportFeedBackground()
        .navigationTitle(guide?.title ?? summary?.title ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar { toolbar }
        .inspectorSheet(item: $exercise) { shown in
            #if os(iOS)
            NavigationStack {
                ExerciseSheet(guideID: guideID, session: shown.session, ref: shown.ref) { exercise = nil }
            }
            #else
            ExerciseSheet(guideID: guideID, session: shown.session, ref: shown.ref) { exercise = nil }
            #endif
        }
        .menuBarActions(\.sectionActions, SectionActions(newItem: { logNew() }, refresh: { await load() }))
        .refreshable { await load() }
        .task { await load() }
        .onChange(of: router.cover == nil) { _, closed in
            if closed { Task { await guides.loadSavedRun(for: guideID) } }
        }
        .onChange(of: workout.isRunning) { _, running in
            if !running { Task { await guides.loadSavedRun(for: guideID) } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await guides.loadSavedRun(for: guideID) } }
        }
        #if DEBUG
        .task {
            await SportScreenshots.programmeAppeared(
                guideID: guideID, guides: guides, ask: { askedSession = $0 },
                open: { exercise = ExerciseShown(session: $0, ref: $1) })
        }
        #endif
    }

    // MARK: Content

    @ViewBuilder private func loaded(_ guide: Guide) -> some View {
        header(guide)
        if let run = savedRun, guide.sessions.indices.contains(run.session) {
            ResumeCard(session: guide.sessions[run.session], run: run) { resume() }
        }
        if guide.sessions.isEmpty {
            EmptyState(SportCopy.string("sport.programme.no-session"))
        } else {
            SportCardGrid(items: Array(guide.sessions.enumerated()).map(IndexedSession.init), width: contentWidth, spacing: Spacing.l) { item in
                SessionCard(
                    session: item.session,
                    isRunning: savedRun?.session == item.index,
                    open: { ref in exercise = ExerciseShown(session: item.index, ref: ref) },
                    start: { start(item.index) },
                    asksToRestart: Binding(get: { askedSession == item.index }, set: { if !$0 { askedSession = nil } }),
                    resume: resume,
                    restart: { restart(item.index) }
                )
            }
        }
        recentSessions
    }

    private func header(_ guide: Guide) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if !guide.description.isEmpty {
                Text(guide.description)
                    .font(.hub.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: HubSize.readingWidth, alignment: .leading)
            }
            FlowLayout(spacing: Spacing.s) {
                Chip(SportCopy.sessions(guide.sessions.count), symbol: "list.bullet.rectangle", tone: .domain(.hub.domainSport))
                if !guide.equipment.isEmpty {
                    Chip(guide.equipment, symbol: "dumbbell", tone: .domain(.hub.domainSport))
                }
            }
        }
    }

    @ViewBuilder private var recentSessions: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            SportSectionTitle(title: SportCopy.string("sport.programme.recent"))
            HStack(spacing: Spacing.s) {
                Button(action: logNew) {
                    Label(SportCopy.sessionLogged, systemImage: "plus")
                }
                NavigationLink(value: Route.sport(.history(day: nil, week: true))) {
                    Label(SportCopy.history, systemImage: "chart.line.uptrend.xyaxis")
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(Color.hub.tint)
            .font(.subheadline.weight(.semibold))

            if recent.isEmpty {
                Text(SportCopy.string("sport.programme.recent.empty"))
                    .font(.hub.body)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, Spacing.s)
            } else {
                SportCardGrid(items: recent, width: contentWidth) { log in
                    let waiting = logs.isWaitingToBeCreated(log.id)
                    Button {
                        router.open(.sport(.editLog(id: log.id)))
                    } label: {
                        LogCard(log: log, isQueued: logs.isQueued(log.id), showsProgramme: false)
                    }
                    .buttonStyle(.plain)
                    .logCardActions(log, waitingToBeSent: waiting) {
                        router.open(.sport(.editLog(id: log.id)))
                    } delete: {
                        actions.delete(log)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
                .animation(HubMotion.rowClear, value: recent.map(\.id))
            }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if let guide, !guide.sessions.isEmpty {
            ToolbarItem(placement: .primaryAction) {
                if savedRun != nil {
                    Button(action: resume) {
                        Label(SportCopy.string("sport.programme.resume.short"), systemImage: "play.fill")
                    }
                } else {
                    Button {
                        start(guides.nextSession(of: guide, after: latest))
                    } label: {
                        Label(SportCopy.string("sport.programme.start.short"), systemImage: "play.fill")
                    }
                }
            }
            #if os(macOS)
            ToolbarItemGroup(placement: .primaryAction) { moreActions }
            #else
            ToolbarItemGroup(placement: .secondaryAction) { moreActions }
            #endif
        }
        #if os(macOS)
        ToolbarItem(placement: .primaryAction) {
            SportRefreshButton { await load() }
        }
        #endif
    }

    @ViewBuilder private var moreActions: some View {
        Button(action: logNew) {
            Label(SportCopy.sessionLogged, systemImage: "plus")
        }
        Button {
            router.open(.sport(.history(day: nil, week: true)))
        } label: {
            Label(SportCopy.history, systemImage: "chart.line.uptrend.xyaxis")
        }
    }

    // MARK: Data

    private var state: Loadable<GuideResponse> { guides.guides[guideID] ?? .empty }
    private var guide: Guide? { guides.guide(guideID) }
    private var summary: GuideSummary? { guides.state.value?.guides.first { $0.id == guideID } }
    private var savedRun: RunState? { guides.savedRun(guideID) }
    private var contentWidth: CGFloat { SportFeed.contentWidth(width) }
    private var latest: WorkoutLog? { recent.first }
    private var actions: SportLogActions { SportLogActions(logs: logs, guides: guides, toasts: toasts) }

    /// The programme's last ten logs: the server's, with what this device just wrote on top and
    /// without what it deleted.
    private var recent: [WorkoutLog] {
        let local = logs.allLogs.filter { $0.guideID == guideID }
        let ids = Set(local.map(\.id))
        let server = logs.visible(guides.recentLogs(guideID).filter { !ids.contains($0.id) })
        return Array((local + server).sorted { $0.sortDate > $1.sortDate }.prefix(10))
    }

    private func load() async {
        await guides.load(guide: guideID)
        await guides.loadSavedRun(for: guideID)
    }

    private func reload() {
        Task { await load() }
    }

    private func logNew() {
        router.open(.sport(.newLog(guideID: guideID)))
    }

    // MARK: Starting

    private func start(_ index: Int) {
        if savedRun != nil {
            askedSession = index
        } else {
            router.open(.runner(.workout(guideID: guideID, session: index)))
        }
    }

    private func resume() {
        guard let run = savedRun else { return }
        router.open(.runner(.workout(guideID: guideID, session: run.session)))
    }

    private func restart(_ index: Int) {
        Task {
            await guides.dropSavedRun(for: guideID)
            router.open(.runner(.workout(guideID: guideID, session: index)))
        }
    }
}

/// The exercise the sheet shows.
private struct ExerciseShown: Identifiable, Hashable {
    let session: Int
    let ref: ExerciseRef
    var id: String { "\(session).\(ref.circuit).\(ref.exercise)" }
}

/// A session with its place in the programme, for the card grid.
private struct IndexedSession: Identifiable {
    let index: Int
    let session: SessionPlan
    var id: Int { index }

    init(_ pair: (offset: Int, element: SessionPlan)) {
        index = pair.offset
        session = pair.element
    }
}

/// "Reprendre · Séance A", the prominent way back into a run under six hours old.
private struct ResumeCard: View {
    let session: SessionPlan
    let run: RunState
    let resume: () -> Void

    var body: some View {
        Button(action: resume) {
            HStack(spacing: Spacing.m) {
                Image(systemName: "play.circle.fill")
                    .font(.system(.largeTitle))
                    .symbolRenderingMode(.hierarchical)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(SportCopy.string("sport.programme.resume \(session.name)"))
                        .font(.system(.headline, design: .rounded))
                    Text(detail)
                        .font(.hub.rowContext)
                        .foregroundStyle(Color.hub.onTint.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color.hub.onTint.secondary)
            }
            .foregroundStyle(Color.hub.onTint)
            .padding(Spacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.hub.tint.gradient, in: .rect(cornerRadius: Radius.hero, style: .continuous))
            .contentShape(.rect(cornerRadius: Radius.hero))
        }
        .buttonStyle(.plain)
        .accessibilityHint(SportCopy.string("sport.programme.resume.hint"))
    }

    private var detail: String {
        let steps = Timeline(session).count
        let step = SportCopy.string("sport.programme.resume.step \(min(run.index + 1, steps)) \(steps)")
        return "\(step) · \(RelativeAge().ago(run.updated, now: HubClock.now))"
    }
}

/// "Actualiser" in the Mac toolbar, where pull to refresh does not exist. ⌘R comes from the
/// Présentation menu through `SectionActions`.
struct SportRefreshButton: View {
    let refresh: @MainActor () async -> Void
    @State private var isRefreshing = false

    var body: some View {
        Button {
            guard !isRefreshing else { return }
            isRefreshing = true
            Task {
                await refresh()
                isRefreshing = false
            }
        } label: {
            Label(SportCopy.string("sport.action.refresh"), systemImage: "arrow.clockwise")
        }
        .disabled(isRefreshing)
    }
}
