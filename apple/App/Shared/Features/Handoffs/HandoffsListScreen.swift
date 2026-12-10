import HubAPI
import HubCore
import HubDesign
import HubStore
import SwiftUI

/// Handoffs (DESIGN §6.6): À toi, Ouverts, Terminés (folded), grouped by repo, newest first.
struct HandoffsListScreen: View {
    @Environment(HandoffsStore.self) private var store
    @Environment(ToastCenter.self) private var toasts
    @Environment(Router.self) private var router
    @State private var showsClosed = false
    @State private var measured = MeasuredWidth()
    private var width: CGFloat { measured.value }
    @State private var guarded: HandoffGuard?
    /// The focused row on the Mac, where the row keys act.
    @State private var ownSelection: String?
    /// The detail pane's selection, when `HandoffsPanes` hosts the list.
    private let paneSelection: Binding<String?>?
    /// A note opened from the keyboard on the Mac.
    @State private var opened: String?
    /// False while a note is pushed over the list, so the menus act on that note, not on the
    /// row selected underneath.
    @State private var isOnTop = false
    /// Rows Space unfolded on the Mac, to peek at the note's first lines (DESIGN §3.4).
    @State private var peeked: Set<String> = []

    /// `showsClosed` starts with Terminés unfolded, for the snapshots.
    init(showsClosed: Bool = false, selection: Binding<String?>? = nil) {
        _showsClosed = State(initialValue: showsClosed)
        paneSelection = selection
    }

    private var selection: Binding<String?> { paneSelection ?? $ownSelection }

    var body: some View {
        ScrollViewReader { proxy in
            list
                .modifier(HandoffsDebugLaunch(showsClosed: $showsClosed) {
                    if let id = store.handoffs.grouped(in: .closed).first?.handoffs.first?.id {
                        proxy.scrollTo(id, anchor: .top)
                    }
                })
        }
    }

    private var list: some View {
        NotesList(selection: selection) {
            if NotesBanners(state: store.state, freshness: freshness, retry: refresh).isVisible {
                NotesBanners(state: store.state, freshness: freshness, retry: refresh)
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
        .navigationTitle(HandoffsCopy.string("handoffs.title"))
        #if os(iOS)
        // The Mac's window bar already has "+" (the compose menu, "Nouveau handoff" in it) and
        // File › Nouveau (⌘N) calls `newItem`: a second "+" would be a duplicate.
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: newHandoff) {
                    Label(HandoffsCopy.string("handoffs.new"), systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(store.isReadOnly)
            }
        }
        #endif
        .refreshable { await store.refresh() }
        .task { await store.refresh() }
        .measuresWidth($measured)
        .itemKeyboard(focused: selection.wrappedValue, unfolded: $peeked) { id in
            store.handoff(id).map { actions(for: $0).leading } ?? []
        }
        .notesListKeys(ids: visibleIDs, selection: selection, open: open) { id in
            if let note = store.handoff(id), actions(for: note).canDelete { actions(for: note).delete() }
        }
        .navigationDestination(item: $opened) { HandoffDetailScreen(id: $0) }
        .onAppear { isOnTop = true }
        .onDisappear { isOnTop = false }
        .menuBarActions(\.sectionActions, SectionActions(newItem: store.isReadOnly ? nil : newHandoff, refresh: { await store.refresh() }))
        .menuBarActions(\.itemActions, focusedActions)
        .animation(.default, value: store.handoffs.map(\.id))
        .animation(.default, value: store.handoffs.map(\.state))
        .handoffGuardDialog($guarded) { item in
            store.perform(item.kind == .delete ? .delete : .cancel, on: item.handoff.id, toasts: toasts)
        }
    }

    /// The selected row's actions for the Élément menu, only while no note covers the list.
    /// Beside a detail pane, the pane publishes its own.
    private var focusedActions: ItemActions? {
        guard isOnTop, opened == nil, paneSelection == nil else { return nil }
        return selection.wrappedValue.flatMap(store.handoff).map { actions(for: $0).itemActions }
    }

    /// Return on the selected row: beside the list when it is in panes, pushed otherwise.
    private func open(_ id: String) {
        if paneSelection == nil { opened = id }
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .empty:
            NotesSkeleton(sections: [(HandoffSection.forYou.title, 2), (HandoffSection.open.title, 3)])
        case .failed(let error, nil):
            Group {
                if error.isConnectivity {
                    EmptyState.offline(retry: refresh)
                } else {
                    EmptyState(
                        NoteErrors.message(error, dataFrom: nil), symbol: ErrorCopy.symbol(for: NoteErrors.errorCase(error, dataFrom: nil)),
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
        let handoffs = store.handoffs
        let showsSpace = handoffs.mixesSpaces
        let forYou = handoffs.grouped(in: .forYou)
        let open = handoffs.grouped(in: .open)
        let closed = handoffs.grouped(in: .closed)

        if forYou.isEmpty && open.isEmpty {
            EmptyState(
                HandoffsCopy.string("handoffs.empty"),
                symbol: "arrow.left.arrow.right",
                actionTitle: store.isReadOnly ? nil : HandoffsCopy.string("handoffs.new"), actionSymbol: "plus", action: newHandoff)
                .notesChromeRow()
        }
        section(.forYou, groups: forYou, showsSpace: showsSpace)
        section(.open, groups: open, showsSpace: showsSpace)
        if !closed.isEmpty {
            Section {
                if showsClosed {
                    rows(closed, showsSpace: showsSpace)
                }
            } header: {
                NotesSectionHeader(title: HandoffSection.closed.title, count: closed.reduce(0) { $0 + $1.handoffs.count }, isExpanded: $showsClosed)
            } footer: {
                footer
            }
            .listSectionSeparator(.hidden, edges: .bottom)
        } else {
            Section { EmptyView() } footer: { footer }
                .listSectionSeparator(.hidden, edges: .bottom)
        }
    }

    @ViewBuilder
    private func section(_ section: HandoffSection, groups: [HandoffGroup], showsSpace: Bool) -> some View {
        if !groups.isEmpty {
            Section {
                rows(groups, showsSpace: showsSpace)
            } header: {
                NotesSectionHeader(title: section.title, count: groups.reduce(0) { $0 + $1.handoffs.count })
            }
        }
    }

    @ViewBuilder
    private func rows(_ groups: [HandoffGroup], showsSpace: Bool) -> some View {
        let labelled = groups.count > 1
        ForEach(groups) { group in
            if labelled {
                NotesGroupLabel(title: group.title, isRef: group.name != nil)
            }
            ForEach(group.handoffs) { handoff in
                let actions = actions(for: handoff)
                HandoffLink(id: handoff.id) {
                    HandoffRow(
                        handoff: handoff, density: notesDensity(width: width), showsSpace: showsSpace,
                        isPending: store.pendingIDs.contains(handoff.id),
                        showsRepo: !(labelled && group.name != nil),
                        peeked: peekBinding(handoff.id))
                }
                .tag(handoff.id)
                .itemActions(leading: actions.leading, trailing: actions.trailing { reply(to: handoff.id) })
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let freshness {
            HStack {
                FreshnessChip(freshness)
                Spacer()
            }
            .padding(.top, Spacing.s)
        }
    }

    // MARK: Actions (DESIGN §4.3)

    private func actions(for handoff: Handoff) -> HandoffActions {
        HandoffActions(handoff: handoff, store: store, toasts: toasts, router: router) { guarded = $0 }
    }

    /// The rows in the order they are drawn, for J and K.
    private var visibleIDs: [String] {
        let handoffs = store.handoffs
        var sections: [HandoffSection] = [.forYou, .open]
        if showsClosed { sections.append(.closed) }
        return sections.flatMap { handoffs.grouped(in: $0).flatMap(\.handoffs).map(\.id) }
    }

    /// Beside the list, the note goes into the detail pane, where the composer waits.
    private func reply(to id: String) {
        if let paneSelection {
            paneSelection.wrappedValue = id
            return
        }
        #if os(macOS)
        opened = id
        #else
        router.open(.handoffs(.detail(id: id)))
        #endif
    }

    /// On the iPhone a tap opens the note, so rows carry no peek.
    private func peekBinding(_ id: String) -> Binding<Bool>? {
        #if os(macOS)
        Binding(
            get: { peeked.contains(id) },
            set: { if $0 { peeked.insert(id) } else { peeked.remove(id) } })
        #else
        nil
        #endif
    }

    private var freshness: Freshness? { store.state.value?.sources.notesFreshness }

    private func refresh() {
        Task { await store.refresh() }
    }

    private func newHandoff() {
        router.open(.handoffs(.new))
    }
}

#Preview("Handoffs") {
    NavigationStack { HandoffsRootView(route: .list) }
        .previewEnvironment()
}

#Preview("Handoffs, dark") {
    NavigationStack { HandoffsRootView(route: .list) }
        .previewEnvironment()
        .preferredColorScheme(.dark)
}
