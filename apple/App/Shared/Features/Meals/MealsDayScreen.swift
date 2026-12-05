import HubAPI
import HubCore
import HubDesign
import HubStore
import SwiftUI

/// The journal's day (DESIGN §7.10, §19.4): the totals card, "Photo du repas", the meal cards,
/// then "Jours précédents". Chevrons, a horizontal swipe and the calendar change the day.
///
/// The layout follows the container only: one column when narrow; the two gauges and the cards
/// in pairs from 600 pt; the day beside "Jours précédents" when wider than tall (the unfolded
/// Duo in landscape, the Mac).
struct MealsDayScreen: View {
    let initialDay: LocalDay?
    @Environment(MealsStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chosenDay: LocalDay?
    @State private var width = MeasuredWidth(wideFrom: 820)
    @State private var showsCalendar = false
    @State private var viewer: ViewerItem?
    @State private var arrivesFrom: Edge = .trailing
    @State private var didRunDemo = false
    @State private var scrollTarget: String?
    @Namespace private var photoNamespace

    struct ViewerItem: Identifiable, Hashable {
        let name: String
        var id: String { name }
    }

    private var today: LocalDay { MealsClock.today(mode: model.mode) }
    private var day: LocalDay { chosenDay ?? initialDay ?? today }

    var body: some View {
        let day = day
        ScrollViewReader { proxy in
            ScrollView {
                arrangement(day: day)
                    .padding(.horizontal, margin)
                    .padding(.top, Spacing.xs)
                    .padding(.bottom, Spacing.jumbo)
                    .frame(maxWidth: 1240)
                    .frame(maxWidth: .infinity)
            }
            .onChange(of: scrollTarget) { _, target in
                guard let target else { return }
                proxy.scrollTo(target, anchor: .top)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.hubGroupedBackground)
        .measuresWidth($width)
        .navigationTitle(Formatters.dayTitle(day, today: today))
        .toolbar { toolbar(day: day) }
        .refreshable { await store.refresh(day: day) }
        .task(id: day) {
            await store.refresh(day: day)
            runDemoIfAsked(day: day)
        }
        #if os(iOS)
            .simultaneousGesture(swipe)
        #endif
        .menuBarActions(\.sectionActions,
            SectionActions(
                newItem: { router.open(.meals(.new(day: day, capture: .text))) },
                refresh: { await store.refresh(day: day) }))
        #if os(iOS)
            .fullScreenCover(item: $viewer) { item in
                NavigationStack {
                    PhotoViewer(name: item.name) { viewer = nil }
                }
                .navigationTransition(.zoom(sourceID: item.name, in: photoNamespace))
            }
        #else
            .sheet(item: $viewer) { item in
                NavigationStack {
                    PhotoViewer(name: item.name) { viewer = nil }
                }
            }
        #endif
    }

    // MARK: Layout

    private var margin: CGFloat {
        #if os(macOS)
        Spacing.macDetailMargin
        #else
        Spacing.screenMargin
        #endif
    }

    /// "Jours précédents" beside the day from 820 pt (the unfolded Duo on its side, a wide Mac
    /// window), from the width alone: the height moves with the bars (`MeasuredWidth`).
    private var sideBySideColumns: Bool {
        width.isWide && !typeSize.isAccessibilitySize
    }

    private var sideWidth: CGFloat { min(max(width.value * 0.34, 300), 400) }

    private var dayColumnWidth: CGFloat {
        sideBySideColumns ? width.value - 2 * margin - sideWidth - Spacing.xxl : width.value
    }

    /// Pairs of cards from 600 pt of container width (DESIGN §19.2 rule 6).
    private var inPairs: Bool { dayColumnWidth >= 600 && !typeSize.isAccessibilitySize }

    @ViewBuilder private func arrangement(day: LocalDay) -> some View {
        let state = store.state(day: day)
        let content = store.content(day: day)
        if sideBySideColumns {
            HStack(alignment: .top, spacing: Spacing.xxl) {
                dayColumn(day: day, state: state, content: content)
                    .frame(maxWidth: .infinity, alignment: .top)
                previousColumn(state: state, content: content)
                    .frame(width: sideWidth)
                    .padding(.top, Spacing.xxl + Spacing.l)
            }
        } else {
            VStack(alignment: .leading, spacing: Spacing.section) {
                dayColumn(day: day, state: state, content: content)
                previousColumn(state: state, content: content)
            }
        }
    }

    @ViewBuilder private func dayColumn(day: LocalDay, state: Loadable<MealsDay>, content: MealsDayContent) -> some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            DaySwitcher(
                day: day, today: today,
                previous: { go(to: day.adding(days: -1)) },
                next: { go(to: day.adding(days: 1)) },
                backToToday: { go(to: today) })
            banner(state: state, day: day)
            Group {
                if state.value != nil {
                    dayBody(content, day: day)
                } else if let error = state.error {
                    // Nothing in memory: the message, then what can still be done offline.
                    VStack(alignment: .leading, spacing: Spacing.l) {
                        failure(error, day: day)
                        dayBody(content, day: day, loaded: false)
                    }
                } else {
                    MealsSkeleton(inPairs: inPairs)
                }
            }
            .id(day)
            .transition(
                reduceMotion
                    ? .opacity
                    : .asymmetric(insertion: .move(edge: arrivesFrom).combined(with: .opacity), removal: .opacity))
        }
    }

    @ViewBuilder private func dayBody(_ content: MealsDayContent, day: LocalDay, loaded: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            if !content.isEmpty, loaded {
                TotalsCard(content: content, sideBySide: inPairs)
                advice(content, day: day)
                    .id(Self.adviceAnchor)
            }
            AddRow(
                photo: { router.open(.meals(.new(day: day, capture: .photo))) },
                write: { router.open(.meals(.new(day: day, capture: .text))) })
            if content.isEmpty {
                if loaded {
                    EmptyState(
                        day == today ? MealsCopy.string("meals.empty.today") : MealsCopy.string("meals.empty.other"),
                        symbol: "camera.macro")
                        .padding(.horizontal, -Spacing.screenMargin)
                }
            } else {
                cards(content)
                    .id(Self.cardsAnchor)
            }
        }
    }

    @ViewBuilder private func cards(_ content: MealsDayContent) -> some View {
        if inPairs {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: Spacing.m, alignment: .top),
                    GridItem(.flexible(), spacing: Spacing.m, alignment: .top),
                ],
                alignment: .leading, spacing: Spacing.m
            ) {
                ForEach(content.cards) { card($0) }
            }
        } else {
            LazyVStack(spacing: Spacing.m) {
                ForEach(content.cards) { card($0) }
            }
        }
    }

    @ViewBuilder private func previousColumn(state: Loadable<MealsDay>, content: MealsDayContent) -> some View {
        if state.value != nil {
            PreviousDaysSection(content: content, today: today) { go(to: $0) }
                .id(Self.previousAnchor)
        } else if state.error == nil {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text(MealsCopy.string("meals.previous.title")).hubSectionHeaderStyle()
                VStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { SkeletonRow(seed: $0).padding(.horizontal, Spacing.cardPadding) }
                }
                .background(Color.hubSecondaryGroupedBackground, in: .rect(cornerRadius: Radius.card, style: .continuous))
            }
        }
    }

    // MARK: Cards

    @ViewBuilder private func advice(_ content: MealsDayContent, day: LocalDay) -> some View {
        switch content.advice {
        case .none:
            if content.canAskAdvice, !store.adviceOff {
                AskAdviceButton { askAdvice(day: day) }
            }
        case .advising:
            AdviceProgressRow()
        case .shown(let advice, let stale, let updating):
            AdviceCard(
                advice: advice, stale: stale, updating: updating, sideBySide: inPairs,
                askAgain: store.adviceOff ? nil : { askAdvice(day: day) },
                openRecipe: { router.open(.recipes(.overview(guideID: $0))) })
        }
    }

    @ViewBuilder private func card(_ card: MealsDayContent.Card) -> some View {
        switch card {
        case .meal(let meal, let estimate, let delivery):
            MealCard(
                moment: meal.moment, time: meal.time, text: meal.text,
                photoName: meal.hasPhoto ? meal.photo : nil, localPhoto: store.localPhotos[meal.id],
                estimate: estimate,
                delivery: delivery == .queued ? .queued : delivery == .saving ? .sending : .synced,
                actions: actions(for: meal, estimate: estimate),
                photoNamespace: photoNamespace)
        case .pending(let pending):
            MealCard(
                moment: pending.input.moment, time: pending.input.time.description, text: pending.input.text,
                photoName: nil, localPhoto: pending.photo, estimate: nil,
                delivery: delivery(of: pending),
                actions: actions(for: pending))
        }
    }

    private func delivery(of pending: MealsStore.PendingMeal) -> MealCard.Delivery {
        switch pending.phase {
        case .sending: .sending
        case .queued: .queued
        case .failed(let error): .failed("\(CommonCopy.sendFailed) · \(ErrorCopy.message(for: error.errorCase))")
        }
    }

    private func actions(for meal: Meal, estimate: EstimateState) -> MealCardActions {
        var actions = MealCardActions()
        if meal.hasPhoto { actions.openPhoto = { viewer = ViewerItem(name: meal.photo) } }
        actions.edit = { router.open(.meals(.edit(id: meal.id))) }
        actions.correct = { router.open(.meals(.correctEstimate(id: meal.id))) }
        actions.delete = { delete(meal) }
        switch estimate {
        case .unavailable: actions.retryEstimate = { retryEstimate(meal) }
        case .shown(let value) where value.lastAttemptFailed: actions.retryEstimate = { retryEstimate(meal) }
        default: break
        }
        return actions
    }

    private func actions(for pending: MealsStore.PendingMeal) -> MealCardActions {
        var actions = MealCardActions()
        if case .failed = pending.phase {
            actions.retrySend = { store.retry(pending: pending.id) }
            actions.discard = { withAnimation(HubMotion.rowClear) { store.discard(pending: pending.id) } }
        }
        return actions
    }

    private func delete(_ meal: Meal) {
        let store = store
        let toasts = toasts
        withAnimation(HubMotion.rowClear) { store.hide(meal) }
        toasts.show(
            ToastItem(
                MealsCopy.string("meals.toast.deleted"),
                symbol: "trash",
                action: { withAnimation(HubMotion.spring) { store.unhide(meal) } },
                onExpire: {
                    Task {
                        do {
                            try await store.commitDelete(meal)
                        } catch {
                            toasts.show(MealsToasts.failure(error, retry: nil))
                        }
                    }
                }))
    }

    private func retryEstimate(_ meal: Meal) {
        let store = store
        let toasts = toasts
        Task {
            do {
                try await store.requestEstimate(meal)
            } catch {
                toasts.show(MealsToasts.failure(error) { retryEstimate(meal) })
            }
        }
    }

    /// "Redemander l'avis" or "Demander l'avis de l’assistant"; a failure says why in a toast, with
    /// "Réessayer" unless the advice is off on the server.
    private func askAdvice(day: LocalDay) {
        let store = store
        let toasts = toasts
        Task {
            do {
                try await store.requestAdvice(day: day)
            } catch {
                if store.adviceOff {
                    toasts.show(ToastItem(MealsCopy.string("meals.advice.off"), symbol: "sparkles", duration: 6))
                } else {
                    toasts.show(MealsToasts.failure(error) { askAdvice(day: day) })
                }
            }
        }
    }

    // MARK: States

    @ViewBuilder private func banner(state: Loadable<MealsDay>, day: LocalDay) -> some View {
        if let error = state.error, state.value != nil {
            if error.isConnectivity {
                SourceBanner.offline(dataFrom: store.checkedAt[day] ?? MealsClock.now(mode: model.mode))
            } else {
                SourceBanner.error(error.errorCase) { Task { await store.refresh(day: day) } }
            }
        }
    }

    @ViewBuilder private func failure(_ error: APIError, day: LocalDay) -> some View {
        if error.isConnectivity {
            EmptyState.offline { Task { await store.refresh(day: day) } }
                .padding(.horizontal, -Spacing.screenMargin)
        } else {
            EmptyState(
                ErrorCopy.message(for: error.errorCase),
                symbol: ErrorCopy.symbol(for: error.errorCase),
                actionTitle: ErrorCopy.isRetryable(error.errorCase) ? CommonCopy.retry : nil,
                actionSymbol: "arrow.clockwise",
                action: { Task { await store.refresh(day: day) } })
                .padding(.horizontal, -Spacing.screenMargin)
        }
    }

    // MARK: Changing the day

    private func go(to target: LocalDay) {
        let target = min(target, today)
        guard target != day else { return }
        arrivesFrom = target < day ? .leading : .trailing
        showsCalendar = false
        withAnimation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion)) { chosenDay = target }
    }

    #if os(iOS)
    /// A drag that starts by the leading edge belongs to the system's back swipe.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                let dx = value.translation.width
                guard value.startLocation.x > Self.backSwipeEdge,
                    abs(dx) > 80, abs(dx) > abs(value.translation.height) * 2
                else { return }
                go(to: day.adding(days: dx > 0 ? -1 : 1))
            }
    }

    private static let backSwipeEdge: CGFloat = 44
    #endif

    @ToolbarContentBuilder private func toolbar(day: LocalDay) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                showsCalendar = true
            } label: {
                Label(MealsCopy.string("meals.action.calendar"), systemImage: "calendar")
            }
            .popover(isPresented: $showsCalendar) {
                MealCalendar(
                    selected: day, today: today, daysWithMeals: store.daysWithMeals, choose: { go(to: $0) })
                    .presentationCompactAdaptation(.popover)
                    .presentationBackground(Color.hubSecondaryGroupedBackground)
            }
            Button {
                router.open(.meals(.new(day: day, capture: .photo)))
            } label: {
                Label(MealsCopy.string("meals.action.photo"), systemImage: "camera.fill")
            }
        }
    }

    /// `-MealsDemo new|edit|correct|photo|calendar|cards|advice|previous|toast|offline-cached|add-offline|back`
    /// in mock mode opens that part of the screen,
    /// so the screenshots of ARCHITECTURE §9.5 can reach it from the command line.
    private func runDemoIfAsked(day: LocalDay) {
        guard !didRunDemo, case .mock = model.mode, let demo = UserDefaults.standard.string(forKey: "MealsDemo") else {
            return
        }
        didRunDemo = true
        let meals = store.state(day: day).value?.meals ?? []
        switch demo {
        case "new": router.open(.meals(.new(day: day, capture: .text)))
        case "edit": if let meal = meals.first(where: \.hasPhoto) ?? meals.first { router.open(.meals(.edit(id: meal.id))) }
        case "correct": if let meal = meals.first(where: { $0.estimate != nil }) { router.open(.meals(.correctEstimate(id: meal.id))) }
        case "photo": if let meal = meals.first(where: \.hasPhoto) { viewer = ViewerItem(name: meal.photo) }
        case "calendar": showsCalendar = true
        case "cards": scrollTarget = Self.cardsAnchor
        case "advice": scrollTarget = Self.adviceAnchor
        case "previous": scrollTarget = Self.previousAnchor
        case "toast": if let meal = meals.last { delete(meal) }
        case "offline-cached":
            Task { await MealsDemo.goOffline(model) { await store.refresh(day: day) } }
        case "add-offline":
            Task {
                await MealsDemo.goOffline(model) { store.create(MealsDemo.offlineMeal(on: day), photo: nil) }
                scrollTarget = Self.cardsAnchor
            }
        case "back":
            go(to: day.adding(days: -3))
        default: break
        }
    }

    private static let cardsAnchor = "meals.cards"
    private static let adviceAnchor = "meals.advice"
    private static let previousAnchor = "meals.previous"
}

/// "‹  Jeudi 26 novembre  ›": the chevrons stay in the content, never in the bar (DESIGN §19.2).
private struct DaySwitcher: View {
    let day: LocalDay
    let today: LocalDay
    let previous: () -> Void
    let next: () -> Void
    let backToToday: () -> Void

    var body: some View {
        HStack(spacing: Spacing.s) {
            Button(action: previous) {
                Label(MealsCopy.string("meals.action.previous_day"), systemImage: "chevron.backward")
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .hubTouchTarget()
            }
            .keyboardShortcut(.leftArrow, modifiers: .command)
            Spacer(minLength: Spacing.s)
            center
            Spacer(minLength: Spacing.s)
            Button(action: next) {
                Label(MealsCopy.string("meals.action.next_day"), systemImage: "chevron.forward")
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .hubTouchTarget()
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)
            .disabled(day >= today)
        }
        .buttonStyle(.borderless)
        .tint(Color.hub.tint)
    }

    /// The date always shows; from two days back "Revenir à aujourd'hui" sits under it.
    @ViewBuilder private var center: some View {
        VStack(spacing: Spacing.xs) {
            Text(fullDate)
                .hubKickerStyle()
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
            if day < today.adding(days: -1) {
                Button(action: backToToday) {
                    Label(MealsCopy.string("meals.action.today"), systemImage: "arrow.uturn.forward")
                        .font(.hub.footnote.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            }
        }
    }

    private var fullDate: String {
        let formatted = day.noon(in: .gmt).formatted(
            Date.FormatStyle(locale: .hub, calendar: Calendar(identifier: .gregorian), timeZone: .gmt)
                .weekday(.wide).day().month(.wide))
        return formatted.prefix(1).uppercased() + formatted.dropFirst()
    }
}

/// "Photo du repas" first, the pencil for a meal without a photo beside it.
private struct AddRow: View {
    let photo: () -> Void
    let write: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.s))
            : AnyLayout(HStackLayout(spacing: Spacing.s))
        layout {
            Button(action: photo) {
                Label(MealsCopy.string("meals.action.photo"), systemImage: "camera.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: HubSize.touchTarget)
            }
            .buttonStyle(.borderedProminent)
            Button(action: write) {
                Label(MealsCopy.string("meals.action.write"), systemImage: "pencil")
                    .labelStyle(AdaptiveLabelStyle(showsTitle: typeSize.isAccessibilitySize))
                    .font(.headline)
                    .frame(minWidth: HubSize.touchTarget, maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: HubSize.touchTarget)
            }
            .buttonStyle(.bordered)
        }
        .buttonBorderShape(.roundedRectangle(radius: Radius.control))
        .controlSize(.large)
        .tint(Color.hub.tint)
    }
}

private struct AdaptiveLabelStyle: LabelStyle {
    let showsTitle: Bool

    func makeBody(configuration: Configuration) -> some View {
        if showsTitle {
            Label(configuration)
        } else {
            configuration.icon
        }
    }
}

/// The first load without a cache: a redacted totals card and two cards, slow shimmer.
private struct MealsSkeleton: View {
    let inPairs: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            RoundedRectangle.hub(Radius.hero)
                .fill(Color.hubSecondaryGroupedBackground)
                .frame(height: inPairs ? 150 : 240)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        ForEach(0..<(inPairs ? 1 : 2), id: \.self) { _ in
                            Capsule().fill(.fill.secondary).frame(width: 90, height: 12)
                            Capsule().fill(.fill.secondary).frame(width: 140, height: 26)
                            Capsule().fill(.fill.tertiary).frame(height: 12)
                        }
                    }
                    .padding(Spacing.cardPadding + Spacing.xxs)
                }
            RoundedRectangle.hub(Radius.control).fill(.fill.tertiary).frame(height: 50)
            ForEach(0..<2, id: \.self) { seed in
                VStack(alignment: .leading, spacing: 0) {
                    Rectangle().fill(.fill.tertiary).aspectRatio(16 / 10, contentMode: .fit)
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        SkeletonRow(seed: seed)
                    }
                    .padding(.horizontal, Spacing.cardPadding)
                }
                .background(Color.hubSecondaryGroupedBackground)
                .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
            }
        }
        .shimmering()
        .accessibilityElement()
        .accessibilityLabel(MealsCopy.string("meals.loading"))
    }
}
