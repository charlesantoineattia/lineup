import HubAPI
import HubCore
import HubDesign
import HubStore
import SwiftUI

/// Tâches de l’assistant (DESIGN §7.11): Aujourd'hui, À venir, Faites. Read-mostly: a task is written by
/// asking the assistant; here it is skipped for today, cancelled or moved to the other space.
struct TasksRootView: View {
    let route: TasksRoute

    var body: some View {
        switch route {
        case .list: TasksListScreen()
        }
    }
}

struct TasksListScreen: View {
    @Environment(TasksStore.self) private var store
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppModel.self) private var model
    @State private var unfolded: Set<String> = []
    @State private var showsPast = false
    @State private var measured = MeasuredWidth()
    private var width: CGFloat { measured.value }
    /// The focused row on the Mac, where the row keys act.
    @State private var selection: String?

    /// `showsPast` starts with Faites unfolded, for the snapshots.
    init(showsPast: Bool = false) {
        _showsPast = State(initialValue: showsPast)
    }

    var body: some View {
        NotesList(selection: $selection) {
            if NotesBanners(state: store.state, freshness: freshness, retry: refresh).isVisible {
                NotesBanners(state: store.state, freshness: freshness, retry: refresh) { TasksCopy.string("tasks.banner.stale \($0)") }
                    .notesChromeRow()
            }
            content
        }
        #if os(iOS)
        .listStyle(.plain)
        #else
        .listStyle(.inset)
        #endif
        .environment(\.defaultMinListRowHeight, Spacing.l)
        .tint(Color.hub.tint)
        .navigationTitle(TasksCopy.string("tasks.title"))
        .refreshable { await store.refresh() }
        .task {
            await store.refresh()
            unfoldForScreenshot()
        }
        .measuresWidth($measured)
        // Space unfolds, E passes today; Return unfolds too, since a task has no detail.
        .itemKeyboard(focused: selection, unfolded: $unfolded) { id in
            store.task(id).map(leadingActions) ?? []
        }
        .notesListKeys(ids: visibleIDs, selection: $selection, open: { unfoldBinding($0).wrappedValue.toggle() }) { id in
            store.perform(.cancel, on: id, toasts: toasts)
        }
        .menuBarActions(\.sectionActions, SectionActions(refresh: { await store.refresh() }))
        .menuBarActions(\.itemActions, selection.flatMap(store.task).map(menuActions))
        .animation(.default, value: store.tasks)
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .empty:
            NotesSkeleton(sections: [(TaskSection.today.title, 3), (TaskSection.later.title, 3)])
        case .failed(let error, nil):
            Group {
                if error.isConnectivity {
                    EmptyState.offline(retry: refresh)
                } else {
                    EmptyState(
                        NoteErrors.message(error, dataFrom: nil), symbol: "icloud.slash",
                        actionTitle: CommonCopy.retry, actionSymbol: "arrow.clockwise", action: refresh)
                }
            }
            .notesChromeRow()
        default:
            sections
        }
    }

    @ViewBuilder
    private var sections: some View {
        let tasks = store.tasks
        let showsSpace = tasks.mixesSpaces
        let today = tasks.lines(in: .today)
        let later = tasks.lines(in: .later)
        let past = tasks.lines(in: .past)

        if today.isEmpty && later.isEmpty {
            EmptyState(TasksCopy.string("tasks.empty"), detail: TasksCopy.string("tasks.empty.detail"), symbol: "sparkles")
                .notesChromeRow()
        }
        section(.today, lines: today, showsSpace: showsSpace)
        section(.later, lines: later, showsSpace: showsSpace)
        Section {
            if showsPast {
                rows(past, showsSpace: showsSpace)
            }
        } header: {
            if !past.isEmpty {
                NotesSectionHeader(title: TaskSection.past.title, count: past.count, isExpanded: $showsPast)
            }
        } footer: {
            footer
        }
    }

    @ViewBuilder
    private func section(_ section: TaskSection, lines: [TaskLine], showsSpace: Bool) -> some View {
        if !lines.isEmpty {
            Section {
                rows(lines, showsSpace: showsSpace)
            } header: {
                NotesSectionHeader(title: section.title, count: lines.count)
            }
        }
    }

    private func rows(_ lines: [TaskLine], showsSpace: Bool) -> some View {
        ForEach(lines) { line in
            TaskRow(
                line: line,
                digestTitle: line.task.foldedInto.flatMap { store.task($0)?.title },
                density: notesDensity(width: width),
                showsSpace: showsSpace,
                isPending: store.pendingIDs.contains(line.id),
                canceledHere: store.canceledIDs.contains(line.id),
                unfolded: unfoldBinding(line.id),
                actions: buttons(for: line.task))
                .tag(line.id)
                .itemActions(leading: leadingActions(line.task), trailing: trailingActions(line.task))
        }
    }

    @ViewBuilder
    private var footer: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label(TasksCopy.string("tasks.footer.ask_assistant"), systemImage: "sparkles")
                .font(.hub.footnote)
                .foregroundStyle(.secondary)
            if let freshness {
                SyncedLine(freshness: freshness)
            }
        }
        .padding(.top, Spacing.m)
    }

    // MARK: Actions (DESIGN §4.3, §7.11)

    private func leadingActions(_ task: AssistantTask) -> [ItemAction] {
        guard !store.isReadOnly, task.state != .past, task.repeats, !task.skippedToday else { return [] }
        return [ItemAction(TasksCopy.string("tasks.action.skip"), symbol: "forward.end", role: .primary, key: "e") {
            store.perform(.skip, on: task.id, toasts: toasts)
        }]
    }

    /// For the Élément menu: "Fait" passes today, "Supprimer" cancels the task.
    private func menuActions(_ task: AssistantTask) -> ItemActions {
        var actions = ItemActions()
        guard !store.isReadOnly, task.state != .past else { return actions }
        if task.repeats && !task.skippedToday { actions.markDone = { store.perform(.skip, on: task.id, toasts: toasts) } }
        actions.delete = { store.perform(.cancel, on: task.id, toasts: toasts) }
        return actions
    }

    /// The rows in the order they are drawn, for J and K.
    private var visibleIDs: [String] {
        let tasks = store.tasks
        var sections: [TaskSection] = [.today, .later]
        if showsPast { sections.append(.past) }
        return sections.flatMap { tasks.lines(in: $0).map(\.id) }
    }

    private func trailingActions(_ task: AssistantTask) -> [ItemAction] {
        guard !store.isReadOnly, task.state != .past else { return [] }
        return [
            ItemAction(TasksCopy.string("tasks.action.cancel_short"), symbol: "xmark.circle", role: .destructive) {
                store.perform(.cancel, on: task.id, toasts: toasts)
            },
            ItemAction(TasksCopy.moveTitle(to: task.space.other), symbol: "arrow.right.arrow.left") {
                store.perform(.move(task.space.other), on: task.id, toasts: toasts)
            },
        ]
    }

    private func buttons(for task: AssistantTask) -> [RowActionButtons.Item] {
        guard !store.isReadOnly, task.state != .past else { return [] }
        var items: [RowActionButtons.Item] = []
        if task.repeats && !task.skippedToday {
            items.append(.init(TasksCopy.string("tasks.action.skip"), symbol: "forward.end", prominent: true) {
                store.perform(.skip, on: task.id, toasts: toasts)
            })
        }
        items.append(.init(TasksCopy.string("tasks.action.cancel"), symbol: "xmark.circle") {
            store.perform(.cancel, on: task.id, toasts: toasts)
        })
        items.append(.init(TasksCopy.moveTitle(to: task.space.other), symbol: "arrow.right.arrow.left") {
            store.perform(.move(task.space.other), on: task.id, toasts: toasts)
        })
        return items
    }

    private func unfoldBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { unfolded.contains(id) },
            set: { if $0 { unfolded.insert(id) } else { unfolded.remove(id) } })
    }

    private var freshness: Freshness? { store.state.value?.sources.notesFreshness }

    private func refresh() {
        Task { await store.refresh() }
    }

    /// Mock mode only: `-TasksUnfold <id>` opens a row, `-TasksShowPast 1` the Faites section,
    /// for screenshots until the shell reads `-HubRoute` (ARCHITECTURE §9.2); delete it then.
    @MainActor private static var unfoldedForScreenshot = false

    private func unfoldForScreenshot() {
        guard case .mock = model.mode, !Self.unfoldedForScreenshot else { return }
        Self.unfoldedForScreenshot = true
        if let id = UserDefaults.standard.string(forKey: "TasksUnfold") { unfolded.insert(id) }
        if UserDefaults.standard.bool(forKey: "TasksShowPast") { showsPast = true }
    }
}

/// One task (DESIGN §7.11): title, time, repeat label, next run; "digest de 3" on a briefing,
/// and a task folded into one drawn under it. Unfolded: what it does and its buttons.
struct TaskRow: View {
    let line: TaskLine
    let digestTitle: String?
    let density: RowDensity
    let showsSpace: Bool
    let isPending: Bool
    let canceledHere: Bool
    let unfolded: Binding<Bool>
    let actions: [RowActionButtons.Item]

    private var task: AssistantTask { line.task }

    var body: some View {
        ItemRow<TaskUnfold>(
            task.title,
            leading: leading,
            context: context,
            trailing: trailing,
            space: showsSpace ? SpaceKind(rawValue: task.space.rawValue) : nil,
            isDimmed: task.state == .past || task.skippedToday,
            density: density,
            indent: line.isNested ? 1 : 0,
            detail: detail,
            capsules: task.digest ? [TasksCopy.string("tasks.row.digest \(task.digestOf ?? 0)")] : [],
            unfolded: hasUnfold ? unfolded : nil
        ) {
            TaskUnfold(details: task.details, schedule: scheduleDetail, actions: actions, isNested: line.isNested)
        }
    }

    private var hasUnfold: Bool { !task.details.isEmpty || !actions.isEmpty }

    private var leading: ItemRow<TaskUnfold>.Leading {
        if task.state == .past { return .status(.ready) }
        if task.digest { return .symbol("newspaper.fill", .hub.assistantText) }
        return .symbol(line.isNested ? "sparkle" : "sparkles", .hub.assistantText)
    }

    /// A task folded into a digest runs with it: its repeat is enough, the digest says when.
    private var context: [ItemRow<TaskUnfold>.Part] {
        let words = task.contextWords(canceledHere: canceledHere)
        return (line.isNested ? Array(words.prefix(1)) : words).map { .text($0) }
    }

    private var trailing: ItemRow<TaskUnfold>.Trailing {
        guard task.state != .past, let time = task.timeText else { return .none }
        return .text(time)
    }

    private var detail: String? {
        var parts: [String] = []
        if let digestTitle { parts.append(TasksCopy.string("tasks.row.folded \(digestTitle)")) }
        if isPending { parts.append(CommonCopy.pendingSend) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "Commencée le 1 nov." and its end, in the unfolded row.
    private var scheduleDetail: String? {
        guard task.state != .past else { return nil }
        if !task.repeats { return NoteDates.moment(task.on).map { TasksCopy.string("tasks.unfold.once \($0)") } }
        guard let start = task.onMoment?.day else { return nil }
        return TasksCopy.string("tasks.unfold.since \(Formatters.dayAndMonth(start, today: NoteDates.today))")
    }
}

/// What an unfolded task row shows: what the task does, when it started, its buttons.
struct TaskUnfold: View {
    let details: String
    let schedule: String?
    let actions: [RowActionButtons.Item]
    let isNested: Bool
    /// `ItemRow` lines the unfolded part up with the title but offers it the row's whole width;
    /// giving back the glyph column keeps the buttons inside the row.
    @ScaledMetric(relativeTo: .body) private var glyphColumn: CGFloat = HubSize.statusGlyph + 4 + Spacing.m
    @ScaledMetric(relativeTo: .footnote) private var indentColumn: CGFloat = 18 + Spacing.m

    var body: some View {
        NarrowerLayout(inset: glyphColumn + (isNested ? indentColumn : 0)) {
            content
        }
        .tint(Color.hub.tint)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if !details.isEmpty {
                Text(verbatim: details)
                    .font(.hub.rowContext)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let schedule {
                Text(verbatim: schedule)
                    .font(.hub.footnote)
                    .foregroundStyle(.secondary)
            }
            if !actions.isEmpty {
                RowActionButtons(actions)
            }
        }
        .padding(.bottom, Spacing.xs)
    }
}

/// "Synchronisé · il y a 4 min": the config repo's freshness under a name that fits a screen
/// that is neither reminders nor handoffs; amber once it ages, as `FreshnessChip` is.
struct SyncedLine: View {
    let freshness: Freshness

    var body: some View {
        if let refreshedAt = freshness.refreshedAt {
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                let now = HubClock.now
                let aging = freshness.level(now: now) > .fresh
                HStack(spacing: Spacing.xs) {
                    if aging {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.hub.statusPendingText)
                            .accessibilityHidden(true)
                    }
                    Text(TasksCopy.string("tasks.footer.synced \(RelativeAge().ago(refreshedAt, now: now))"))
                        .monospacedDigit()
                        .foregroundStyle(aging ? Color.hub.statusPendingText : .secondary)
                }
                .font(.hub.meta)
            }
        }
    }
}

/// Offers its content `inset` points less than it is offered, and says it is that narrow.
struct NarrowerLayout: Layout {
    let inset: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let width = proposal.width.map { max($0 - inset, 0) }
        return child.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

#Preview("Tâches de l’assistant") {
    NavigationStack { TasksRootView(route: .list) }
        .previewEnvironment()
}

#Preview("Tâches de l’assistant, dark") {
    NavigationStack { TasksRootView(route: .list) }
        .previewEnvironment()
        .preferredColorScheme(.dark)
}
