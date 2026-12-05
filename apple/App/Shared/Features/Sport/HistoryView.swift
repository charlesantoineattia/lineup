import HubCore
import HubDesign
import HubStore
import SwiftUI

/// Historique des séances (DESIGN §7.5): a day or a week of logged sessions, the week strip to
/// move around, and the weeks before.
struct HistoryView: View {
    enum Mode: Hashable {
        case day
        case week
    }

    @Environment(GuidesStore.self) private var guides
    @Environment(LogsStore.self) private var logs
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.paneContext) private var pane
    @State private var mode: Mode
    @State private var anchor: LocalDay
    @State private var direction: Edge = .trailing
    @State private var measured = MeasuredWidth()
    private var width: CGFloat { measured.value }
    /// Inside `HistoryPanes`: the log whose form shows beside the week.
    private let selection: Binding<String?>?

    init(day: LocalDay?, week: Bool, selection: Binding<String?>? = nil) {
        let today = HubClock.today(in: .current)
        _anchor = State(initialValue: min(day ?? today, today))
        _mode = State(initialValue: day == nil || week ? .week : .day)
        self.selection = selection
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.section) {
                navigator
                SportStatusBanner(
                    error: shown == nil ? nil : logs.state(week: weekStart).error,
                    dataFrom: logs.fetched(week: weekStart),
                    offlineMessage: SportCopy.string("sport.history.offline")
                ) { reload() }
                if logs.pendingCount > 0 {
                    SourceBanner(SportCopy.string("sport.history.pending \(logs.pendingCount)"), symbol: "arrow.triangle.2.circlepath", tone: .caution)
                }
                content
                    .id(rangeID)
                    .transition(stepTransition)
                previousWeeks
                Button {
                    router.open(.sport(.newLog(guideID: nil)))
                } label: {
                    Label(SportCopy.addLogged, systemImage: "plus")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Spacing.xs)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: Radius.control))
                .controlSize(.large)
                .tint(Color.hub.tint)
            }
            .sportFeedMargins()
            .frame(maxWidth: SportMetrics.feedMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .animation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion), value: rangeID)
        }
        .measuresWidth($measured)
        .sportFeedBackground()
        .navigationTitle(SportCopy.historyTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    router.open(.sport(.newLog(guideID: nil)))
                } label: {
                    Label(SportCopy.addLogged, systemImage: "plus")
                }
            }
            #if os(macOS)
            ToolbarItem(placement: .primaryAction) {
                SportRefreshButton { await refresh() }
            }
            #endif
        }
        .menuBarActions(\.sectionActions, SectionActions(
            newItem: { router.open(.sport(.newLog(guideID: nil))) },
            refresh: { await refresh() }
        ))
        .refreshable { await refresh() }
        .task(id: weekStart) { await logs.refresh(week: weekStart) }
        .task { await logs.refreshRecent() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await logs.syncWithOutbox() } }
        }
        .onChange(of: logs.revealed) { _, revealed in
            guard let day = revealed?.day else { return }
            direction = day < anchor ? .leading : .trailing
            withAnimation(HubMotion.spring) {
                anchor = min(day, today)
                mode = .day
            }
        }
    }

    // MARK: Day or week, and the strip

    private var navigator: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Picker(SportCopy.string("sport.history.mode"), selection: $mode.animation(HubMotion.spring)) {
                Text(SportCopy.string("sport.history.mode.day")).tag(Mode.day)
                Text(SportCopy.string("sport.history.mode.week")).tag(Mode.week)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .sensoryFeedback(.selection, trigger: mode)

            HStack(spacing: Spacing.s) {
                stepButton(-1)
                VStack(spacing: Spacing.xxs) {
                    Text(title)
                        .font(.system(.headline, design: .rounded))
                        .contentTransition(.opacity)
                    Text(subtitle)
                        .font(.hub.meta)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                stepButton(1)
            }

            WeekStrip(start: weekStart, today: today, sessions: sessionsByDay, selected: mode == .day ? anchor : nil) { day in
                direction = day < anchor ? .leading : .trailing
                withAnimation(HubMotion.spring) {
                    anchor = day
                    mode = .day
                }
            }
            .gesture(swipe)

            if let shown, !shown.isEmpty {
                FlowLayout(spacing: Spacing.s) {
                    Chip(SportCopy.sessions(shown.count), symbol: "figure.strengthtraining.traditional", tone: .domain(.hub.domainSport))
                    let total = shown.compactMap(\.seconds).reduce(0, +)
                    if total > 0 {
                        Chip(Formatters.duration((total + 30) / 60 * 60), symbol: "timer")
                    }
                }
            }
        }
        .hubCard(radius: Radius.hero)
        .focusable()
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: .down) { press in
            guard press.modifiers.isEmpty else { return .ignored }
            step(press.key == .leftArrow ? -1 : 1)
            return .handled
        }
    }

    private func stepButton(_ sign: Int) -> some View {
        let forward = sign > 0
        return Button {
            step(sign)
        } label: {
            Image(systemName: forward ? "chevron.forward" : "chevron.backward")
                .font(.body.weight(.semibold))
                .hubTouchTarget()
        }
        .buttonStyle(.borderless)
        .tint(Color.hub.tint)
        .disabled(forward && !canGoForward)
        .accessibilityLabel(SportCopy.string(stepLabel(forward)))
    }

    private func stepLabel(_ forward: Bool) -> String.LocalizationValue {
        switch (mode, forward) {
        case (.day, false): "sport.history.previous.day"
        case (.day, true): "sport.history.next.day"
        case (.week, false): "sport.history.previous.week"
        case (.week, true): "sport.history.next.week"
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height), abs(value.translation.width) > 44 else { return }
                step(value.translation.width < 0 ? 1 : -1)
            }
    }

    // MARK: The sessions

    @ViewBuilder private var content: some View {
        if let shown {
            if shown.isEmpty {
                EmptyState(SportCopy.string(mode == .day ? "sport.history.empty.day" : "sport.history.empty.week"), symbol: "calendar")
                    .padding(.horizontal, -Spacing.screenMargin)
            } else if mode == .day {
                SportCardGrid(items: shown, width: SportFeed.contentWidth(width)) { card($0) }
                    .animation(HubMotion.rowClear, value: shown.map(\.id))
            } else {
                // One grid for the whole week, so sessions of different days sit side by side.
                SportCardGrid(items: groupedByDay(shown), width: SportFeed.contentWidth(width), spacing: Spacing.l) { group in
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        SportSectionTitle(title: Formatters.dayTitle(group.day, today: today))
                        ForEach(group.logs) { card($0) }
                    }
                }
                .animation(HubMotion.rowClear, value: shown.map(\.id))
            }
        } else if let error = logs.state(week: weekStart).error, error.isConnectivity {
            EmptyState(
                SportCopy.string("sport.history.offline"), symbol: "wifi.slash",
                actionTitle: CommonCopy.retry, actionSymbol: "arrow.clockwise"
            ) { reload() }
            .padding(.horizontal, -Spacing.screenMargin)
        } else if let error = logs.state(week: weekStart).error {
            SportErrorState(error: error) { reload() }
                .padding(.horizontal, -Spacing.screenMargin)
        } else {
            VStack(spacing: Spacing.m) { SportSkeleton(rows: 3) }
        }
    }

    private func card(_ log: WorkoutLog) -> some View {
        Group {
            if let selection, pane.isSplit {
                let isSelected = selection.wrappedValue == log.id
                PaneLink(value: log.id) {
                    LogCard(log: log, isQueued: logs.isQueued(log.id))
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                    .strokeBorder(Color.hub.tint, lineWidth: 2)
                            }
                        }
                }
            } else {
                Button {
                    open(log)
                } label: {
                    LogCard(log: log, isQueued: logs.isQueued(log.id))
                }
            }
        }
        .buttonStyle(.plain)
        .logCardActions(log, waitingToBeSent: logs.isWaitingToBeCreated(log.id)) {
            open(log)
        } delete: {
            if selection?.wrappedValue == log.id { selection?.wrappedValue = nil }
            SportLogActions(logs: logs, guides: guides, toasts: toasts).delete(log)
        }
    }

    /// Beside the week when the panes are split, else the form's sheet.
    private func open(_ log: WorkoutLog) {
        if let selection, pane.isSplit {
            selection.wrappedValue = log.id
        } else {
            router.open(.sport(.editLog(id: log.id)))
        }
    }

    @ViewBuilder private var previousWeeks: some View {
        let weeks = logs.recentWeeks(before: weekStart.adding(days: 6)).filter { $0.start != weekStart }.prefix(12)
        if !weeks.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.s) {
                SportSectionTitle(title: SportCopy.string("sport.history.previous-weeks"))
                VStack(spacing: 0) {
                    ForEach(Array(weeks.enumerated()), id: \.element.start) { index, week in
                        if index > 0 { Divider().padding(.leading, Spacing.cardPadding) }
                        Button {
                            direction = week.start < weekStart ? .leading : .trailing
                            withAnimation(HubMotion.spring) {
                                anchor = week.start
                                mode = .week
                            }
                        } label: {
                            HStack(spacing: Spacing.m) {
                                Text(Formatters.weekTitle(week.start, today: today))
                                    .font(.hub.rowTitle)
                                    .foregroundStyle(.primary)
                                Spacer(minLength: Spacing.s)
                                Text(SportCopy.sessions(week.sessions))
                                    .font(.hub.rowContext.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, Spacing.cardPadding)
                            .frame(minHeight: HubSize.touchTarget + Spacing.s)
                            .contentShape(.rect)
                        }
                        .buttonStyle(SportRowButtonStyle())
                        .accessibilityElement(children: .combine)
                    }
                }
                .background(Color.hubSecondaryGroupedBackground, in: .rect(cornerRadius: Radius.card, style: .continuous))
            }
        }
    }

    // MARK: Data

    private var today: LocalDay { HubClock.today(in: .current) }
    private var weekStart: LocalDay { anchor.weekStart }
    private var rangeID: String { mode == .day ? "d\(anchor)" : "w\(weekStart)" }

    /// The logs of the day or the week shown, or nil before anything is loaded.
    private var shown: [WorkoutLog]? {
        mode == .day ? logs.logs(on: anchor) : logs.logs(inWeekOf: anchor)
    }

    private var sessionsByDay: [LocalDay: Int] {
        Dictionary(grouping: logs.logs(inWeekOf: anchor) ?? [], by: \.day).mapValues(\.count)
    }

    private func groupedByDay(_ list: [WorkoutLog]) -> [DayLogs] {
        Dictionary(grouping: list, by: \.day)
            .map { DayLogs(day: $0.key, logs: $0.value.sorted { $0.sortDate > $1.sortDate }) }
            .sorted { $0.day > $1.day }
    }

    private var title: String {
        mode == .day ? Formatters.dayTitle(anchor, today: today) : Formatters.weekTitle(weekStart, today: today)
    }

    /// The week's span, or the day's place in its week.
    private var subtitle: String {
        let end = weekStart.adding(days: 6)
        let span = "\(Formatters.dayAndMonth(weekStart, today: today)) – \(Formatters.dayAndMonth(end, today: today))"
        return mode == .day ? Formatters.weekTitle(weekStart, today: today) + " · " + span : span
    }

    /// The new day or week comes in from the side it was stepped to; the old one fades.
    private var stepTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let offset = direction == .trailing ? Spacing.xxl : -Spacing.xxl
        return .asymmetric(insertion: .offset(x: offset).combined(with: .opacity), removal: .opacity)
    }

    private var canGoForward: Bool {
        mode == .day ? anchor < today : weekStart.adding(days: 6) < today
    }

    private func step(_ sign: Int) {
        guard sign < 0 || canGoForward else { return }
        direction = sign > 0 ? .trailing : .leading
        withAnimation(HubMotion.spring) {
            anchor = min(anchor.adding(days: sign * (mode == .day ? 1 : 7)), today)
        }
    }

    private func refresh() async {
        async let week: Void = logs.refresh(week: weekStart)
        async let recent: Void = logs.refreshRecent()
        _ = await (week, recent)
    }

    private func reload() {
        Task { await refresh() }
    }
}

/// The sessions of one day, a cell of the week's grid.
private struct DayLogs: Identifiable {
    let day: LocalDay
    let logs: [WorkoutLog]
    var id: LocalDay { day }
}
