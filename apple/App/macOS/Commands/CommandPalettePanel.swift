import AppKit
import HubAPI
import HubCore
import HubDesign
import SwiftUI

/// What the palette is showing: the query, the selected row, and an item's actions. A class so
/// the key monitor's handler and the hosted tests read and drive the same state as the view.
@Observable @MainActor
final class PaletteState {
    var text: String
    var selection = 0
    var actionsFor: SearchItem?
    /// The query and the row to come back to when Esc leaves an item's actions.
    var returnTo: (text: String, selection: Int)?

    init(text: String = "") {
        self.text = text
    }
}

/// The ⌘K palette, a centred 640 pt panel over the window (DESIGN §3.5): one field, grouped
/// results, fully keyboard driven. ↑ ↓ move, Return runs, ⌘Return lists the item's actions,
/// Esc steps back then closes. The split view of the shell overlays it while `isPresented`.
struct CommandPalettePanel: View {
    @Binding var isPresented: Bool
    private let initialActionsFor: String?

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var state: PaletteState
    @State private var sessionSearch: SessionSearchModel
    @State private var memo = PaletteMemo()
    @State private var appeared = false
    @FocusState private var fieldFocused: Bool

    init(isPresented: Binding<Bool>) {
        self.init(isPresented: isPresented, query: "")
    }

    /// Opens on a query, or on an item's actions (snapshots and the shell's launch arguments).
    /// `state` and `sessionSearch` are given by the hosted tests to drive and read the panel.
    init(
        isPresented: Binding<Bool>, query: String, actionsFor itemID: String? = nil,
        state: PaletteState? = nil, sessionSearch: SessionSearchModel? = nil
    ) {
        _isPresented = isPresented
        initialActionsFor = itemID
        _state = State(initialValue: state ?? PaletteState(text: query))
        _sessionSearch = State(initialValue: sessionSearch ?? SessionSearchModel())
    }

    var body: some View {
        let engine = engine()
        let sections = sections(engine)
        let entries = sections.flatMap(\.entries)
        ZStack(alignment: .top) {
            Color.black.opacity(PaletteMetrics.backdropOpacity)
                .ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture { close() }
                .accessibilityHidden(true)
            panel(sections: sections, entries: entries)
                .padding(.top, PaletteMetrics.topInset)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.97, anchor: .top)
                .opacity(appeared ? 1 : 0)
        }
        .onAppear {
            let launch = PaletteLaunch.take()
            if state.text.isEmpty, !launch.isEmpty { state.text = launch }
            rememberFocus()
            fieldFocused = true
            if let initialActionsFor, state.actionsFor == nil { state.actionsFor = engine.item(id: initialActionsFor) }
            withAnimation(HubMotion.adapted(.spring(response: 0.28, dampingFraction: 0.86), reduceMotion: reduceMotion)) { appeared = true }
            runSessionSearch()
            CommandKeyMonitor.shared.palette = .init(window: memo.window) { handleMenuKey($0) }
        }
        .onDisappear {
            CommandKeyMonitor.shared.palette = nil
            restoreFocus()
        }
        .task {
            await SearchLoader.loadMissing(model)
            if let initialActionsFor, state.actionsFor == nil {
                state.actionsFor = self.engine().item(id: initialActionsFor)
            }
        }
        .onChange(of: state.text) { _, _ in runSessionSearch() }
        .onChange(of: model.scope) { _, _ in runSessionSearch() }
    }

    private func panel(sections: [PaletteSection], entries: [PaletteEntry]) -> some View {
        VStack(spacing: 0) {
            field(entries: entries)
            Divider()
            if sections.isEmpty, !isLoadingSessions {
                emptyResult
            } else {
                resultList(sections: sections, entries: entries)
            }
            Divider()
            footer(entries: entries)
        }
        .frame(width: HubSize.paletteWidth)
        .background(.regularMaterial, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay { RoundedRectangle.hub(Radius.card).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5) }
        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
        .hubFloatingShadow()
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel(SearchCopy.string("palette.title"))
    }

    // MARK: Field

    private func field(entries: [PaletteEntry]) -> some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: state.actionsFor == nil ? "magnifyingglass" : "bolt.circle")
                .font(.title3.weight(.medium))
                .foregroundStyle(.secondary)
                .contentTransition(.symbolEffect(.replace))
            if let item = state.actionsFor {
                Chip(item.title, symbol: item.group.symbol, tone: .tint, size: .small)
                    .lineLimit(1)
                    .frame(maxWidth: 260, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
            }
            TextField(prompt, text: typedText)
                .textFieldStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
                .font(.title3)
                .focused($fieldFocused)
                .onKeyPress(.downArrow) {
                    move(1, count: entries.count)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    move(-1, count: entries.count)
                    return .handled
                }
                // ⌘Return never reaches here: the key monitor takes it before the menus do.
                .onKeyPress(.return, phases: .down) { _ in
                    run(entries, wantsActions: false)
                    return .handled
                }
                .onKeyPress(.escape) {
                    back()
                    return .handled
                }
                .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")]) { press in
                    let backwards = press.key != .tab || press.modifiers.contains(.shift)
                    move(backwards ? -1 : 1, count: entries.count)
                    return .handled
                }
                .accessibilityLabel(SearchCopy.string("palette.field"))
            Chip(model.scope.searchKind.name, tone: .neutral, size: .small)
                .fixedSize()
                .accessibilityLabel(SearchCopy.format("palette.scope \(model.scope.searchKind.name)"))
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.m + 2)
    }

    /// What the person types moves the selection back to the first row; the panel's own
    /// changes (restoring a query) keep theirs.
    private var typedText: Binding<String> {
        Binding {
            state.text
        } set: { new in
            state.text = new
            state.selection = 0
        }
    }

    private var prompt: String {
        state.actionsFor == nil ? SearchCopy.string("palette.prompt") : SearchCopy.string("palette.prompt.actions")
    }

    // MARK: Results

    private func resultList(sections: [PaletteSection], entries: [PaletteEntry]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                    ForEach(sections) { section in
                        if section.kind == .group(.sessions) || section.kind == .fallback {
                            sessionsLoading
                        }
                        if section.kind != .fallback {
                            sectionHeader(section)
                        }
                        ForEach(section.entries) { entry in
                            let index = entries.firstIndex { $0.id == entry.id } ?? 0
                            PaletteRowView(entry: entry, isSelected: index == state.selection, showsSpace: model.scope == .all)
                                .id(entry.id)
                                .onContinuousHover { phase in hover(phase, index: index) }
                                .onTapGesture { perform(entry) }
                                .accessibilityAddTraits(index == state.selection ? [.isButton, .isSelected] : .isButton)
                                .accessibilityAction { perform(entry) }
                        }
                    }
                    if !sections.contains(where: { $0.kind == .group(.sessions) || $0.kind == .fallback }) {
                        sessionsLoading
                    }
                    if sessionsOffline {
                        Label(SearchCopy.string("search.sessions.offline"), systemImage: "wifi.slash")
                            .font(.hub.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, Spacing.l)
                            .padding(.vertical, Spacing.s)
                    }
                }
                .padding(.vertical, Spacing.s)
            }
            .frame(maxHeight: 440)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: state.selection) { _, new in
                guard entries.indices.contains(new) else { return }
                proxy.scrollTo(entries[new].id, anchor: nil)
                // Focus stays in the field, so VoiceOver is told which row the arrows reached.
                AccessibilityNotification.Announcement(entries[new].title).post()
            }
        }
    }

    /// The Sessions skeleton, where the group will land: before the fallback row.
    @ViewBuilder
    private var sessionsLoading: some View {
        if isLoadingSessions {
            sectionHeader(title: SearchGroup.sessions.title, symbol: SearchGroup.sessions.symbol, color: SearchGroup.sessions.color)
            ForEach(0..<2, id: \.self) { SkeletonRow(seed: $0 + 3, density: .compact).padding(.horizontal, Spacing.m) }
        }
    }

    private func sectionHeader(_ section: PaletteSection) -> some View {
        let group: SearchGroup? = if case .group(let group) = section.kind { group } else { nil }
        let symbol = group?.symbol ?? (section.kind == .inbox ? "tray.full" : section.kind == .recents ? "clock" : "bolt")
        return sectionHeader(title: section.title, symbol: symbol, color: group?.color ?? .secondary, count: section.showsCount ? section.total : nil)
    }

    private func sectionHeader(title: String, symbol: String, color: Color, count: Int? = nil) -> some View {
        SearchSectionHeader(title: title, symbol: symbol, color: color, count: count)
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.s + 2)
            .padding(.bottom, Spacing.xs)
    }

    private var emptyResult: some View {
        VStack(spacing: Spacing.s) {
            Image(systemName: "magnifyingglass")
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text(SearchCopy.format("search.empty \(state.text.trimmingCharacters(in: .whitespaces))"))
                .font(.hub.body.weight(.medium))
                .foregroundStyle(.secondary)
            Text(SearchCopy.string("palette.empty.hint"))
                .font(.hub.footnote)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.xxxl)
        .accessibilityElement(children: .combine)
    }

    private func footer(entries: [PaletteEntry]) -> some View {
        let selected = entries.indices.contains(state.selection) ? entries[state.selection] : nil
        return HStack(spacing: Spacing.l) {
            KeyHint(keys: "↑↓", label: SearchCopy.string("palette.hint.move"))
            KeyHint(keys: "↩", label: state.actionsFor == nil && selected?.item != nil ? SearchCopy.string("palette.hint.open") : SearchCopy.string("palette.hint.run"))
            if state.actionsFor == nil, selected?.item != nil {
                KeyHint(keys: "⌘↩", label: SearchCopy.string("palette.hint.actions"))
            }
            Spacer()
            KeyHint(keys: "esc", label: state.actionsFor == nil ? CommonCopy.close : SearchCopy.string("palette.hint.back"))
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s + 1)
        .background(.quaternary.opacity(0.35))
    }

    // MARK: Data

    private func engine() -> PaletteEngine {
        PaletteEngine(model: model, recents: SearchRecents.for(model).items, limit: 4)
    }

    private func sections(_ engine: PaletteEngine) -> [PaletteSection] {
        if let item = state.actionsFor {
            let tokens = SearchMatcher.tokens(state.text)
            let actions = engine.actions(for: item).filter {
                tokens.isEmpty || SearchMatcher.score(tokens: tokens, fields: [.init(SearchMatcher.normalize($0.title), weight: 1)]) != nil
            }
            return actions.isEmpty ? [] : [PaletteSection(kind: .itemActions, entries: actions, total: actions.count)]
        }
        var sections = engine.sections(for: state.text).filter { $0.kind != .group(.sessions) || sessionsOffline }
        if case .loaded(let result) = sessionSearch.state, !result.results.isEmpty {
            let entries = result.results.prefix(4).map(Self.sessionEntry)
            let index = sections.firstIndex { $0.kind == .fallback } ?? sections.endIndex
            sections.insert(PaletteSection(kind: .group(.sessions), entries: Array(entries), total: result.totalSessions), at: index)
        }
        // Searching the sessions again for what they just found nothing for would be a dead end.
        if sessionSearch.isSettledEmpty { sections.removeAll { $0.kind == .fallback } }
        return sections
    }

    /// A session found in its transcript, as an item: it has its actions and goes in the recents.
    private static func sessionEntry(_ result: SessionSearchResult) -> PaletteEntry {
        var entry = PaletteEntry(item: SearchIndex.session(result.session, message: result.hits.first?.index))
        entry.preview = result.hits.first.map { HighlightedText(marked: $0.snippet).plain }
        return entry
    }

    private var isLoadingSessions: Bool {
        guard state.actionsFor == nil, case .loading = sessionSearch.state else { return false }
        return true
    }

    private var sessionsOffline: Bool {
        guard state.actionsFor == nil, case .failed(_, let error) = sessionSearch.state else { return false }
        return error.isConnectivity
    }

    private func runSessionSearch() {
        guard state.actionsFor == nil else { return sessionSearch.cancel() }
        sessionSearch.search(state.text, scope: model.scope, client: model.repository.client)
    }

    // MARK: Keys

    /// The menu keys while the palette is shown, seen by the key monitor before the menus:
    /// ⌘Return lists the actions (the Élément menu has it for "Ouvrir dans le navigateur"),
    /// ⌘K closes, ⇧⌘N turns to the verbs, and ⌘N ⌘F ⇧⌘F stay in the field instead of acting
    /// on the list behind.
    private func handleMenuKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (flags, key) {
        case (.command, "\r"), (.command, "\u{3}"):
            run(sections(engine()).flatMap(\.entries), wantsActions: true)
        case (.command, "k"):
            close()
        case ([.command, .shift], "n"):
            state.actionsFor = nil
            state.text = ">"
            state.selection = 0
            fieldFocused = true
        case (.command, "n"), (.command, "f"), ([.command, .shift], "f"):
            fieldFocused = true
        default:
            return false
        }
        return true
    }

    private func move(_ step: Int, count: Int) {
        guard count > 0 else { return }
        state.selection = (state.selection + step + count) % count
    }

    /// Selects the row under the pointer only when the pointer moved: rows scrolling under a
    /// still pointer while the arrows move must not take the selection.
    private func hover(_ phase: HoverPhase, index: Int) {
        guard case .active = phase else { return }
        let location = NSEvent.mouseLocation
        guard location != memo.pointer else { return }
        memo.pointer = location
        state.selection = index
    }

    private func run(_ entries: [PaletteEntry], wantsActions: Bool) {
        guard entries.indices.contains(state.selection) else { return }
        let entry = entries[state.selection]
        if wantsActions, state.actionsFor == nil, let item = entry.item {
            showActions(for: item)
        } else if !wantsActions || state.actionsFor != nil {
            perform(entry)
        }
    }

    private func perform(_ entry: PaletteEntry) {
        if case .showActions = entry.command, let item = entry.item {
            showActions(for: item)
            return
        }
        let recents = SearchRecents.for(model)
        if let id = entry.item?.id ?? state.actionsFor?.id { recents.opened(id) }
        if state.actionsFor == nil { recents.searched(state.text) }
        else if let query = state.returnTo?.text { recents.searched(query) }
        close()
        PalettePerformer.perform(entry.command, model: model, openURL: openURL)
    }

    private func showActions(for item: SearchItem) {
        state.returnTo = (state.text, state.selection)
        withAnimation(HubMotion.adapted(.easeOut(duration: 0.15), reduceMotion: reduceMotion)) {
            state.actionsFor = item
            state.text = ""
            state.selection = 0
        }
        sessionSearch.cancel()
    }

    /// Esc: out of an item's actions back to the results it came from, then clears the
    /// query, then closes.
    private func back() {
        if state.actionsFor != nil {
            let returnTo = state.returnTo
            withAnimation(HubMotion.adapted(.easeOut(duration: 0.15), reduceMotion: reduceMotion)) {
                state.actionsFor = nil
                state.text = returnTo?.text ?? ""
                state.selection = returnTo?.selection ?? 0
            }
            state.returnTo = nil
        } else if !state.text.isEmpty {
            state.text = ""
            state.selection = 0
        } else {
            close()
        }
    }

    private func close() {
        isPresented = false
    }

    // MARK: Focus

    private func rememberFocus() {
        let window = NSApp.keyWindow
        memo.window = window
        memo.responder = window?.firstResponder
        memo.pointer = NSEvent.mouseLocation
    }

    /// DESIGN §3.5: focus goes back where it was when the palette opened.
    private func restoreFocus() {
        guard let window = memo.window, let responder = memo.responder else { return }
        window.makeFirstResponder(responder)
    }
}

/// What the panel keeps between passes without drawing again: where focus was, and the pointer.
@MainActor
private final class PaletteMemo {
    weak var window: NSWindow?
    weak var responder: NSResponder?
    var pointer: CGPoint?
}

/// The panel's own measures, local to it until the design tokens carry an overlay scrim.
private enum PaletteMetrics {
    static let backdropOpacity = 0.18
    /// From the window's top to the panel, under the toolbar.
    static let topInset: CGFloat = 96
}

/// One row of the palette: the `ItemRow` of the item, a selection fill, and the key that runs
/// it on the selected row.
private struct PaletteRowView: View {
    let entry: PaletteEntry
    let isSelected: Bool
    let showsSpace: Bool

    var body: some View {
        HStack(spacing: Spacing.s) {
            SearchResultRow(entry: entry, density: .compact, showsSpace: showsSpace)
                .proLockRedacted(space: entry.item == nil ? nil : entry.space)
            if isSelected, let key = entry.keyHint ?? (entry.item != nil ? "↩" : nil) {
                KeyCap(key)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, Spacing.s)
        .background {
            if isSelected {
                RoundedRectangle.hub(Radius.thumbnail)
                    .fill(Color.hub.tint.opacity(0.16))
            }
        }
        .padding(.horizontal, Spacing.s)
        .contentShape(.rect)
    }
}

/// A key drawn as a key cap, with what it does.
private struct KeyHint: View {
    let keys: String
    let label: String

    var body: some View {
        HStack(spacing: Spacing.xs) {
            KeyCap(keys)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct KeyCap: View {
    let key: String

    init(_ key: String) {
        self.key = key
    }

    var body: some View {
        Text(key)
            .font(.caption.weight(.medium).monospaced())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 18)
            .background(.fill.tertiary, in: .rect(cornerRadius: 4, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.separator.opacity(0.7), lineWidth: 0.5) }
    }
}

#Preview("Palette") {
    CommandPalettePanel(isPresented: .constant(true))
        .frame(width: 1000, height: 700)
        .previewEnvironment()
}

#Preview("Palette, rappel") {
    CommandPalettePanel(isPresented: .constant(true), query: "rappel appeler le comptable demain 9h")
        .frame(width: 1000, height: 700)
        .previewEnvironment()
}
