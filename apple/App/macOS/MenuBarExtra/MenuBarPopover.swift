import HubAPI
import HubCore
import HubDesign
import HubStore
import SwiftUI

/// The menu bar popover (DESIGN §11.5), 360 × 480: the field, the sentence, "En cours",
/// "À traiter", "Aujourd'hui", then the scope, the freshness and the way to the app.
/// Keyboard first: the field has focus on open, ↓ enters the list, every row can be selected,
/// Return opens (or pauses what runs), E / A / S act on the inbox rows.
struct MenuBarPopover: View {
    static let size = CGSize(width: 360, height: 480)

    @Bindable var controller: MenuBarController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings
    @FocusState private var focus: Focus?
    @State private var selection: String?
    private let keepsState: Bool

    enum Focus: Hashable {
        case field
        case list
    }

    /// Row tags beside the items' own ids.
    enum Tag {
        static let quickReminder = "quick-reminder"
        static let meals = "meals"
        static let workout = "workout"
        static func timer(_ key: String) -> String { "timer:\(key)" }
    }

    /// `keepsState` leaves the field and `selection` as given on appear, for snapshots.
    init(controller: MenuBarController, selection: String? = nil, keepsState: Bool = false) {
        self.controller = controller
        _selection = State(initialValue: selection)
        self.keepsState = keepsState
    }

    private var model: AppModel { controller.model }
    private var isSearching: Bool { !controller.query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            MenuBarField(
                text: $controller.query, focus: $focus, hint: controller.hotKeyHint, isEnabled: controller.isPaired,
                onSubmit: submit, onDown: enterList
            )
            .padding(.horizontal, Spacing.m)
            .padding(.top, Spacing.m)
            .padding(.bottom, Spacing.s)
            banners
            content
                .frame(maxHeight: .infinity, alignment: .top)
            Divider()
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .undoToast(model.toasts)
        .onAppear {
            if !keepsState {
                controller.query = ""
                selection = nil
            }
            controller.popoverAppeared()
            focus = controller.isPaired ? .field : nil
        }
        .onDisappear {
            selection = nil
            controller.popoverDisappeared()
        }
        .onChange(of: controller.query) { selection = nil }
        .onKeyPress(.escape) {
            if isSearching {
                controller.query = ""
                focus = .field
                return .handled
            }
            dismiss()
            return .handled
        }
    }

    // MARK: Banners and states

    @ViewBuilder
    private var banners: some View {
        switch model.pairing {
        case .unpaired:
            SourceBanner(
                MenuBarCopy.string("menubar.unpaired"), symbol: "link",
                action: SourceBanner.Action(MenuBarCopy.string("menubar.unpaired.action")) { open { controller.showApp() } }
            )
            .padding(.horizontal, Spacing.m)
        case .revoked:
            SourceBanner.unpaired { open { controller.showApp() } }
                .padding(.horizontal, Spacing.m)
        case .paired:
            if let error = model.overview.state.error, error.isConnectivity, let overview = controller.overview {
                SourceBanner.offline(dataFrom: overview.generatedAt)
                    .padding(.horizontal, Spacing.m)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !controller.isPaired {
            // The banner says it all; search and quick add need a paired hub.
            Color.clear
        } else if isSearching {
            resultsList
        } else {
            switch model.overview.state {
            case .empty:
                VStack(alignment: .leading, spacing: 0) {
                    SkeletonRow(seed: 1, density: .compact).frame(maxWidth: 220)
                    SkeletonRow(seed: 2, density: .compact)
                    SkeletonRow(seed: 3, density: .compact)
                    SkeletonRow(seed: 4, density: .compact)
                }
                .padding(.horizontal, Spacing.l)
                .shimmering()
            case .failed(let error, nil):
                let failure = ErrorCase(menuBar: error)
                let retry: @MainActor @Sendable () -> Void = { [controller] in Task { await controller.reload() } }
                EmptyState(
                    ErrorCopy.message(for: failure), symbol: ErrorCopy.symbol(for: failure),
                    actionTitle: ErrorCopy.isRetryable(failure) ? CommonCopy.retry : nil, actionSymbol: "arrow.clockwise",
                    action: ErrorCopy.isRetryable(failure) ? retry : nil
                )
                .padding(.horizontal, Spacing.l)
            default:
                mainList
            }
        }
    }

    // MARK: The main list

    private var shownAttention: [AttentionItem] { Array(controller.attention.prefix(5)) }

    /// Every selectable row, top to bottom.
    private var mainTags: [String] {
        let now = controller.now
        var tags: [String] = []
        if controller.workout != nil { tags.append(Tag.workout) }
        tags += (controller.timers.ringing + controller.timers.running(at: now)).map { Tag.timer($0.key) }
        tags += shownAttention.map(\.id)
        tags += controller.remindersLater.map { AttentionItem(menuBarReminder: $0).id }
        if controller.meals != nil { tags.append(Tag.meals) }
        return tags
    }

    private var mainList: some View {
        let attention = controller.attention
        let shown = shownAttention
        return List(selection: $selection) {
            SentenceHeader(
                count: attention.count, now: controller.now, rounded: model.scope == .perso,
                checkedAt: model.overview.state.fetchedAt, nextReminder: controller.nextReminderTime
            )
            .listRowSeparator(.hidden)
            .selectionDisabled()

            LiveSection(controller: controller)

            if !shown.isEmpty {
                Section {
                    ForEach(shown) { item in
                        AttentionRow(item: item, controller: controller, showsSpace: model.scope == .all, isSelected: selection == item.id) {
                            open { controller.open(item) }
                        }
                        .menuBarRow(item.id)
                        .proLockRedacted(space: item.space)
                    }
                    if attention.count > shown.count {
                        Button(CommonCopy.seeAll(attention.count)) { open { controller.openToday() } }
                            .buttonStyle(.link)
                            .font(.hub.rowContext)
                            .selectionDisabled()
                            .listRowSeparator(.hidden)
                    }
                } header: {
                    SectionTitle(MenuBarCopy.string("menubar.section.attention"))
                }
            }

            TodayGlance(controller: controller, open: open)
        }
        .modifier(listKeyboard(rows: shown, tags: mainTags))
    }

    // MARK: Results of the field

    @ViewBuilder
    private var resultsList: some View {
        let results = controller.results
        let parse = controller.quickReminder
        List(selection: $selection) {
            switch parse {
            case .reminder(let reminder):
                QuickReminderRow(reminder: reminder, today: controller.today)
                    .menuBarRow(Tag.quickReminder)
            case .missingTitle:
                Label(MenuBarCopy.string("menubar.quick.missing_title"), systemImage: "bell.badge")
                    .font(.hub.rowContext)
                    .foregroundStyle(.secondary)
                    .selectionDisabled()
            case .notReminder:
                EmptyView()
            }
            if !results.isEmpty {
                Section {
                    ForEach(results) { item in
                        AttentionRow(item: item, controller: controller, showsSpace: model.scope == .all, isSelected: selection == item.id) {
                            open { controller.open(item) }
                        }
                        .menuBarRow(item.id)
                        .proLockRedacted(space: item.space)
                    }
                } header: {
                    SectionTitle(MenuBarCopy.string("menubar.section.results"))
                }
            } else if parse == .notReminder, controller.overview != nil {
                Text(MenuBarCopy.string("menubar.results.none \(controller.query.trimmingCharacters(in: .whitespaces))"))
                    .font(.hub.rowContext)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
            }
            if case .failed(let error, nil) = model.overview.state {
                let failure = ErrorCase(menuBar: error)
                Label(ErrorCopy.message(for: failure), systemImage: ErrorCopy.symbol(for: failure))
                    .font(.hub.rowContext)
                    .foregroundStyle(.secondary)
                    .padding(.top, Spacing.s)
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
            }
        }
        .modifier(listKeyboard(rows: results, tags: resultTags(results, parse)))
    }

    private func resultTags(_ results: [AttentionItem], _ parse: QuickReminder.Parse) -> [String] {
        var tags: [String] = []
        if case .reminder = parse { tags.append(Tag.quickReminder) }
        return tags + results.map(\.id)
    }

    private func listKeyboard(rows: [AttentionItem], tags: [String]) -> MenuBarListKeyboard {
        MenuBarListKeyboard(
            focus: $focus, selection: $selection, controller: controller, rows: rows, firstTag: tags.first,
            activate: activate
        )
    }

    // MARK: Footer

    /// One line of controls, then the freshness chips on one line that truncates.
    private var footer: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.s) {
                ScopePicker(selection: scopeBinding, hiddenAttention: hiddenAttention)
                    .disabled(!controller.isPaired)
                    .fixedSize()
                Group {
                    Button {
                        Task { await controller.refresh() }
                    } label: {
                        Label(MenuBarCopy.string("menubar.footer.refresh"), systemImage: "arrow.clockwise")
                            .labelStyle(.iconOnly)
                            .symbolEffect(.rotate, isActive: controller.isRefreshing)
                    }
                    .help(MenuBarCopy.string("menubar.footer.refresh"))
                    .keyboardShortcut("r")
                    .disabled(controller.isRefreshing || !controller.isPaired)
                    Button {
                        open {
                            NSApp.activate()
                            openSettings()
                        }
                    } label: {
                        Label(MenuBarCopy.string("menubar.footer.settings"), systemImage: "gearshape")
                            .labelStyle(.iconOnly)
                    }
                    .help(MenuBarCopy.string("menubar.footer.settings"))
                    .keyboardShortcut(",")
                }
                .buttonStyle(.borderless)
                .font(.body)
                Spacer(minLength: 0)
                Button(MenuBarCopy.string("menubar.footer.open_app")) { open { controller.showApp() } }
                    .keyboardShortcut("o")
                    .controlSize(.small)
                    .fixedSize()
            }

            let chips = controller.overview?.sources.menuBarFreshness ?? []
            if !chips.isEmpty {
                HStack(spacing: Spacing.s) {
                    ForEach(chips, id: \.source) { FreshnessChip($0) }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
            }
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
    }

    private var scopeBinding: Binding<ScopeKind> {
        Binding {
            ScopeKind(rawValue: model.scope.rawValue) ?? .all
        } set: { kind in
            controller.setScope(Scope(rawValue: kind.rawValue) ?? .all)
        }
    }

    private var hiddenAttention: [SpaceKind: Int] {
        guard let counts = controller.overview?.counts else { return [:] }
        return [.pro: counts.proAttention, .perso: counts.persoAttention]
    }

    // MARK: Actions

    private func submit() {
        if controller.submit() { focus = .field }
    }

    private func enterList() {
        focus = .list
        selection = isSearching ? resultTags(controller.results, controller.quickReminder).first : mainTags.first
    }

    /// Return on a selected row: what a double click does.
    private func activate(_ tag: String) -> Bool {
        if tag == Tag.quickReminder {
            _ = controller.submit()
            focus = .field
            return true
        }
        if tag == Tag.meals {
            open { controller.openMeals() }
            return true
        }
        if tag == Tag.workout {
            controller.toggleWorkout()
            return true
        }
        let now = controller.now
        if let timer = (controller.timers.ringing + controller.timers.running(at: now)).first(where: { Tag.timer($0.key) == tag }) {
            timer.done ? controller.stop(timer: timer) : controller.toggle(timer: timer)
            return true
        }
        let items = (isSearching ? controller.results : shownAttention)
            + controller.remindersLater.map { AttentionItem(menuBarReminder: $0) }
        guard let item = items.first(where: { $0.id == tag }) else { return false }
        open { controller.open(item) }
        return true
    }

    /// Closes the popover, then runs what goes to the main window.
    private func open(_ action: @escaping @MainActor () -> Void) {
        dismiss()
        action()
    }
}

// MARK: - The list's keyboard

private struct MenuBarListKeyboard: ViewModifier {
    let focus: FocusState<MenuBarPopover.Focus?>.Binding
    @Binding var selection: String?
    let controller: MenuBarController
    /// The inbox rows, whose E / A / S keys act.
    let rows: [AttentionItem]
    let firstTag: String?
    let activate: (String) -> Bool

    func body(content: Content) -> some View {
        content
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.bottom, Spacing.s, for: .scrollContent)
            .environment(\.defaultMinListRowHeight, HubSize.macRowCompact)
            .focused(focus, equals: .list)
            .itemKeyboard(focused: rows.first { $0.id == selection }?.id) { id in
                rows.first { $0.id == id }.map { controller.actions(for: $0).map(\.itemAction) } ?? []
            }
            .onKeyPress(.return) {
                guard let selection, activate(selection) else { return .ignored }
                return .handled
            }
            .onKeyPress(.upArrow) {
                guard selection == nil || selection == firstTag else { return .ignored }
                selection = nil
                focus.wrappedValue = .field
                return .handled
            }
    }
}

// MARK: - Field

private struct MenuBarField: View {
    @Binding var text: String
    var focus: FocusState<MenuBarPopover.Focus?>.Binding
    let hint: String?
    let isEnabled: Bool
    let onSubmit: () -> Void
    let onDown: () -> Void

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(MenuBarCopy.string("menubar.field.label"), text: $text, prompt: Text(MenuBarCopy.string("menubar.field.placeholder")))
                .textFieldStyle(.plain)
                .font(.hub.body)
                .focused(focus, equals: .field)
                .onSubmit(onSubmit)
                .onKeyPress(.downArrow) {
                    onDown()
                    return .handled
                }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Label(CommonCopy.cancel, systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.tertiary)
            } else if let hint {
                Text(hint)
                    .font(.hub.meta)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Spacing.m - 2)
        .padding(.vertical, Spacing.s)
        .background(.quaternary.opacity(0.7), in: .rect(cornerRadius: Radius.control, style: .continuous))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
    }
}

// MARK: - Sentence

private struct SentenceHeader: View {
    let count: Int
    let now: Date
    let rounded: Bool
    let checkedAt: Date?
    let nextReminder: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(.hub)))
                .hubKickerStyle()
            Text(MenuBarCopy.sentence(count: count))
                .font(.hub.todaySentence(rounded: rounded))
                .contentTransition(.numericText(value: Double(count)))
                .animation(HubMotion.spring, value: count)
                .fixedSize(horizontal: false, vertical: true)
            if count == 0, let second {
                Text(second)
                    .font(.hub.rowContext)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, Spacing.xxs)
        .padding(.bottom, Spacing.xs)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var second: String? {
        var lines: [String] = []
        if let checkedAt { lines.append(MenuBarCopy.string("menubar.checked \(RelativeAge().clock(checkedAt))")) }
        if let nextReminder { lines.append(MenuBarCopy.string("menubar.next_reminder \(nextReminder)")) }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }
}

private struct SectionTitle: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .hubSectionHeaderStyle()
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - À traiter

private struct AttentionRow: View {
    let item: AttentionItem
    let controller: MenuBarController
    let showsSpace: Bool
    let isSelected: Bool
    let open: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let actions = controller.actions(for: item)
        let showsActions = isHovered || isSelected
        HStack(spacing: Spacing.s) {
            ItemRow(
                item.title,
                titleLanguage: item.kind == .pr || item.kind == .review ? Locale.Language(identifier: "en") : nil,
                leading: .status(item.menuBarStatus),
                context: context,
                trailing: showsActions || item.at == nil ? .none : .age(item.at ?? .now),
                space: showsSpace ? SpaceKind(rawValue: item.space.rawValue) : nil,
                isUnread: item.unread,
                density: .compact
            )
            if showsActions {
                InlineActions(actions: actions)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .animation(HubMotion.adapted(.easeOut(duration: 0.15), reduceMotion: reduceMotion), value: showsActions)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .itemActions(leading: actions.filter(\.isPrimary).map(\.itemAction), trailing: actions.filter { !$0.isPrimary }.map(\.itemAction))
        .onTapGesture(count: 2, perform: open)
    }

    private var context: [ItemRow<EmptyView>.Part] {
        var parts: [ItemRow<EmptyView>.Part] = []
        if let ref = item.ref, !ref.isEmpty { parts.append(.ref(ref)) }
        if let phrase = MenuBarCopy.reason(item.reason) { parts.append(.status(phrase, item.menuBarStatus)) }
        return parts
    }
}

/// The row's actions as small borderless buttons, shown on hover or focus.
private struct InlineActions: View {
    let actions: [MenuBarAction]

    var body: some View {
        HStack(spacing: Spacing.xxs) {
            ForEach(actions) { action in
                Button(action: action.perform) {
                    Label(action.title, systemImage: action.symbol)
                        .labelStyle(.iconOnly)
                        .frame(width: 22, height: 22)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(action.isPrimary ? Color.hub.tint : .secondary)
                .help(action.helpText)
            }
        }
        .font(.body.weight(.medium))
    }
}

// MARK: - En cours

private struct LiveSection: View {
    let controller: MenuBarController

    var body: some View {
        let now = controller.now
        let timers = controller.timers.ringing + controller.timers.running(at: now)
        let workout = controller.workout
        if !timers.isEmpty || workout != nil {
            Section {
                if let workout {
                    WorkoutRow(live: workout, now: now, controller: controller)
                        .menuBarRow(MenuBarPopover.Tag.workout)
                }
                ForEach(timers) { timer in
                    TimerLiveRow(timer: timer, now: now, controller: controller)
                        .menuBarRow(MenuBarPopover.Tag.timer(timer.key))
                }
            } header: {
                SectionTitle(MenuBarCopy.string("menubar.section.live"))
            }
        }
    }
}

private struct TimerLiveRow: View {
    let timer: KitchenTimer
    let now: Date
    let controller: MenuBarController

    var body: some View {
        HStack(spacing: Spacing.s) {
            ItemRow(
                timer.label,
                leading: .symbol(timer.done ? "bell.and.waves.left.and.right.fill" : "timer", timer.done ? Color.hub.timerAlarm : Color.hub.domainRecipes),
                context: [.text(timer.guide.isEmpty ? MenuBarCopy.string("menubar.live.timer") : timer.guide)],
                trailing: trailing,
                density: .compact
            )
            .symbolEffect(.wiggle, isActive: timer.done)
            if timer.done {
                LiveButton(MenuBarCopy.string("menubar.action.add_minute"), symbol: "plus") { controller.addMinute(timer) }
                LiveButton(MenuBarCopy.string("menubar.action.stop"), symbol: "stop.fill", tint: .hub.timerAlarm) { controller.stop(timer: timer) }
            } else {
                LiveButton(
                    MenuBarCopy.string(timer.isPaused ? "menubar.action.resume" : "menubar.action.pause"),
                    symbol: timer.isPaused ? "play.fill" : "pause.fill"
                ) { controller.toggle(timer: timer) }
                LiveButton(MenuBarCopy.string("menubar.action.stop"), symbol: "xmark") { controller.stop(timer: timer) }
            }
        }
    }

    private var trailing: ItemRow<EmptyView>.Trailing {
        if timer.done { return .text(MenuBarCopy.string("menubar.live.ringing")) }
        if timer.isPaused { return .text("\(Formatters.clock(timer.remaining(at: now))) · \(MenuBarCopy.string("menubar.live.paused"))") }
        return .countdown(timer.end)
    }
}

private struct WorkoutRow: View {
    let live: WorkoutEngine.Live
    let now: Date
    let controller: MenuBarController

    var body: some View {
        let step = live.timeline[live.run.index]
        let paused = live.pausedRemaining != nil
        HStack(spacing: Spacing.s) {
            ItemRow(
                live.guide.title,
                leading: .symbol("figure.strengthtraining.traditional", Color.hub.domainSport),
                context: [.text(sessionName), .text(step?.kind.label ?? MenuBarCopy.string("menubar.live.workout"))],
                trailing: trailing,
                density: .compact
            )
            LiveButton(
                MenuBarCopy.string(paused ? "menubar.action.resume" : "menubar.action.pause"),
                symbol: paused ? "play.fill" : "pause.fill"
            ) { controller.toggleWorkout() }
            LiveButton(MenuBarCopy.string("menubar.action.finish"), symbol: "stop.fill") { controller.finishWorkout() }
        }
    }

    private var sessionName: String {
        live.guide.sessions.indices.contains(live.session) ? live.guide.sessions[live.session].name : live.guide.title
    }

    private var trailing: ItemRow<EmptyView>.Trailing {
        if let remaining = live.pausedRemaining { return .text("\(Formatters.clock(remaining)) · \(MenuBarCopy.string("menubar.live.paused"))") }
        if let end = live.stepEndsAt { return .countdown(end) }
        return .none
    }
}

private struct LiveButton: View {
    let title: String
    let symbol: String
    let tint: Color?
    let action: @MainActor () -> Void

    init(_ title: String, symbol: String, tint: Color? = nil, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.caption.weight(.semibold))
                .frame(width: 22, height: 22)
                .background(.quaternary, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .foregroundStyle(tint ?? .primary)
        .help(title)
    }
}

// MARK: - Aujourd'hui

private struct TodayGlance: View {
    let controller: MenuBarController
    let open: (@escaping @MainActor () -> Void) -> Void

    var body: some View {
        let reminders = controller.remindersLater
        let meals = controller.meals
        if !reminders.isEmpty || meals != nil {
            Section {
                ForEach(reminders) { reminder in
                    let item = AttentionItem(menuBarReminder: reminder)
                    ItemRow(
                        reminder.title,
                        leading: .symbol("bell", Color.hub.domainReminders),
                        context: reminder.group.map { [.text($0)] } ?? [],
                        trailing: reminder.menuBarNextTime.map { .text(Formatters.time($0)) } ?? .none,
                        space: controller.model.scope == .all ? SpaceKind(rawValue: reminder.space.rawValue) : nil,
                        density: .compact
                    )
                    .opensInApp { open { controller.open(item) } }
                    .menuBarRow(item.id)
                    .proLockRedacted(space: item.space)
                }
                if let meals {
                    MealLine(meals: meals)
                        .opensInApp { open { controller.openMeals() } }
                        .menuBarRow(MenuBarPopover.Tag.meals)
                }
            } header: {
                SectionTitle(MenuBarCopy.string("menubar.section.today"))
            }
        }
    }
}

private extension View {
    /// A selectable row, with the tight insets of a compact Mac list (DESIGN §4.1).
    func menuBarRow(_ value: String) -> some View {
        tag(value).listRowInsets(EdgeInsets(top: 0, leading: Spacing.s, bottom: 0, trailing: Spacing.s))
    }

    /// A double click, and VoiceOver's default action, open the row in the main window.
    func opensInApp(_ open: @escaping () -> Void) -> some View {
        contentShape(.rect)
            .onTapGesture(count: 2, perform: open)
            .accessibilityAction { open() }
            .accessibilityAction(named: Text(MenuBarCopy.string("menubar.action.open"))) { open() }
    }
}

/// "2 repas · 64 g prot", with the protein against its band.
private struct MealLine: View {
    let meals: MealsToday

    var body: some View {
        let band = meals.targets.proteinG
        let protein = Int(meals.proteinG.rounded())
        HStack(spacing: Spacing.m) {
            ItemRow(
                MenuBarCopy.string("menubar.meals \(meals.meals) \(protein)"),
                leading: .symbol("fork.knife", Color.hub.domainMeals),
                context: [.text(MenuBarCopy.string("menubar.meals.band \(Int(band.low)) \(Int(band.high))"))],
                density: .compact
            )
            BandGauge(HubCore.Gauge(value: meals.proteinG, band: TargetBand(low: band.low, high: band.high)), style: .mini)
                .frame(width: 56)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MenuBarCopy.string("menubar.meals.spoken \(meals.meals) \(protein) \(Int(band.low)) \(Int(band.high))"))
    }
}

// MARK: - Quick add

private struct QuickReminderRow: View {
    let reminder: QuickReminder
    let today: LocalDay

    var body: some View {
        HStack(spacing: Spacing.s) {
            ItemRow(
                reminder.title,
                leading: .symbol("bell.badge.fill", Color.hub.domainReminders),
                context: [.text(MenuBarCopy.string("menubar.quick.when \(reminder.when(today: today))"))],
                // Two lines: the day and time read are what the preview is for.
                density: .regular,
                accessibilityLabel: MenuBarCopy.string("menubar.quick.preview \(reminder.when(today: today)) \(reminder.title)")
            )
            Text(MenuBarCopy.string("menubar.quick.hint"))
                .font(.hub.meta)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Spacing.s)
                .padding(.vertical, Spacing.xxs)
                .background(.quaternary, in: .capsule)
                .fixedSize()
        }
    }
}

extension Reminder {
    /// The time of `next` ("2026-11-26 19:30"), when it has one.
    var menuBarNextTime: LocalTime? {
        guard let next, let space = next.firstIndex(of: " ") else { return nil }
        return LocalTime(next[next.index(after: space)...])
    }
}

extension MenuBarController {
    /// "19 h 30": the next reminder of the day, for the sentence's second line.
    var nextReminderTime: String? {
        remindersLater.compactMap(\.menuBarNextTime).min().map(Formatters.time)
    }
}
