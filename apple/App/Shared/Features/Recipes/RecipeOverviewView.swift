import HubAPI
import HubCore
import HubDesign
import HubStore
import SwiftUI

/// A recipe or a guide (DESIGN §7.7): kicker, large title, description, chips, "Commencer pas à
/// pas" (or "Reprendre"), the running timers of this guide, the checklist and the steps. From
/// 600 pt of width the checklist sits on the left and the steps on the right (DESIGN §19.2).
struct RecipeOverviewView: View {
    let guideID: String
    @Environment(GuidesStore.self) private var store
    @Environment(TimerEngine.self) private var engine
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var measured = MeasuredWidth(wideFrom: 600)
    @State private var titleInBar = false
    @State private var confirmsDelete = false

    private func actions(_ guide: Guide) -> RecipeActions {
        RecipeActions(id: guide.id, title: guide.title, kind: guide.kind, store: store, toasts: toasts, router: router)
    }

    private var isMac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    private var state: Loadable<GuideResponse> { store.guides[guideID] ?? .empty }
    private var guide: Guide? { state.value?.guide }
    private var width: CGFloat { measured.value }
    private var isWide: Bool { measured.isWide }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.section) {
                if let banner { banner }
                if let guide, store.hiddenIDs.contains(guide.id) {
                    // Deleted here, behind the undo toast (the Mac's detail column stays open).
                    EmptyState(RecipesCopy.deletedToast(guide.kind), symbol: "trash", placement: .center)
                } else if let guide {
                    loaded(guide)
                } else if let error = state.error {
                    failure(error)
                } else {
                    loading
                }
            }
            .frame(maxWidth: 1040, alignment: .leading)
            .padding(.horizontal, margin)
            .padding(.top, Spacing.s)
            .padding(.bottom, Spacing.jumbo)
            .frame(maxWidth: .infinity)
        }
        .background(Color.hubGroupedBackground)
        .measuresWidth($measured)
        // The large title is in the content; the bar takes it once it has scrolled away.
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 110 } action: { _, past in
            titleInBar = past
        }
        .navigationTitle(titleInBar || isMac ? guide?.title ?? "" : "")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            // ▶ only once "Commencer pas à pas" has scrolled away with the title: never twice
            // on screen.
            if let guide, !guide.steps.isEmpty, titleInBar {
                ToolbarItem(placement: .primaryAction) {
                    Button(engine.savedStep(for: guide.id) == nil ? RecipesCopy.startShort : RecipesCopy.resumeShort, systemImage: "play.fill") {
                        openStepper(at: nil)
                    }
                }
            }
            if let guide, guide.kind != .workout {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        RecipeMenuItems(actions: actions(guide)) { confirmsDelete = true }
                    } label: {
                        Label(CommonCopy.more, systemImage: "ellipsis")
                    }
                    .recipeDeleteConfirmation(guide.kind, isPresented: $confirmsDelete) {
                        actions(guide).delete()
                        dismiss()
                    }
                }
            }
        }
        .menuBarActions(\.itemActions, guide.map { actions($0).itemActions { confirmsDelete = true } })
        .refreshable { await store.load(guide: guideID) }
        .task(id: guideID) { await store.load(guide: guideID) }
    }

    private var margin: CGFloat {
        #if os(macOS)
        Spacing.macDetailMargin
        #else
        Spacing.screenMargin
        #endif
    }

    // MARK: Loaded

    @ViewBuilder
    private func loaded(_ guide: Guide) -> some View {
        header(guide)
        if !guide.steps.isEmpty { primary(guide) }
        let running = engine.timers(of: guide.id)
        if !running.isEmpty { timersCard(running) }
        if isWide {
            HStack(alignment: .top, spacing: Spacing.l) {
                ChecklistCard(guide: guide)
                    .frame(width: max(280, (width - margin * 2) * 0.4))
                StepsCard(guide: guide, current: engine.savedStep(for: guide.id))
            }
        } else {
            ChecklistCard(guide: guide)
            StepsCard(guide: guide, current: engine.savedStep(for: guide.id))
        }
    }

    private func header(_ guide: Guide) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label {
                Text(RecipesCopy.kicker(guide.kind))
            } icon: {
                Image(systemName: symbol(guide.kind)).foregroundStyle(color(guide.kind))
            }
            .hubKickerStyle()
            Text(guide.title)
                .font(.hub.rootTitle(rounded: true))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !guide.description.isEmpty {
                Text(guide.description)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.s) {
                if !guide.servings.isEmpty {
                    Chip(guide.servings, symbol: "fork.knife", tone: .domain(color(guide.kind)))
                }
                if guide.durationMinutes > 0 {
                    Chip(RecipesCopy.duration(minutes: guide.durationMinutes), symbol: "timer", tone: .domain(color(guide.kind)))
                }
                Chip(RecipesCopy.steps(guide.steps.count), symbol: "list.number", tone: .domain(color(guide.kind)))
            }
            .padding(.top, Spacing.xs)
        }
    }

    private func primary(_ guide: Guide) -> some View {
        let saved = engine.savedStep(for: guide.id).map { min($0, guide.steps.count - 1) }
        return VStack(alignment: isWide ? .leading : .center, spacing: Spacing.xs) {
            Button {
                openStepper(at: saved)
            } label: {
                Label(saved == nil ? RecipesCopy.start : RecipesCopy.resume, systemImage: "play.fill")
                    .font(.headline)
                    .kitchenProminentLabel()
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: Radius.control))
            .tint(Color.hub.domainRecipes)
            .frame(maxWidth: isWide ? 420 : .infinity)
            .accessibilityValue(saved.map { RecipesCopy.stepPosition($0 + 1, of: guide.steps.count) } ?? "")
            if let saved {
                Text(RecipesCopy.stepPosition(saved + 1, of: guide.steps.count))
                    .font(.hub.number(.footnote, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: isWide ? 420 : .infinity, alignment: isWide ? .leading : .center)
                    .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.l) { secondary(guide) }
                    VStack(spacing: 0) { secondary(guide) }
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
                .tint(Color.hub.tint)
                .frame(maxWidth: isWide ? 420 : .infinity, alignment: isWide ? .leading : .center)
            }
        }
        .animation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion), value: saved)
    }

    /// "Recommencer au début" and "Arrêter le pas à pas", under a saved step.
    @ViewBuilder
    private func secondary(_ guide: Guide) -> some View {
        Button(RecipesCopy.restart) {
            engine.finishCooking(guideID: guide.id)
            openStepper(at: 0)
        }
        .frame(minHeight: HubSize.touchTarget)
        Button(RecipesCopy.stopStepper) { engine.finishCooking(guideID: guide.id) }
            .frame(minHeight: HubSize.touchTarget)
    }

    private func timersCard(_ timers: [KitchenTimer]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(RecipesCopy.timersTitle)
                .font(.hub.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            ForEach(timers.sorted { $0.end < $1.end }) { timer in
                let step = Int(timer.key.split(separator: ":").last ?? "") ?? 0
                TimerButton(guideID: guideID, guideTitle: timer.guide, step: step, seconds: Int(timer.total), label: timer.label)
            }
        }
        .hubCard(radius: Radius.card)
    }

    // MARK: States

    private var loading: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Capsule().fill(.fill.secondary).frame(width: 80, height: 12)
                Capsule().fill(.fill.secondary).frame(width: 260, height: 30)
                Capsule().fill(.fill.secondary).frame(width: 200, height: 14)
            }
            .shimmering()
            VStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { SkeletonRow(seed: $0) }
            }
            .hubCard()
        }
        .accessibilityElement()
        .accessibilityLabel(CommonCopy.string("common.loading"))
    }

    @ViewBuilder
    private func failure(_ error: APIError) -> some View {
        if error.isConnectivity {
            EmptyState.offline { Task { await store.load(guide: guideID) } }
        } else {
            let failure = RecipesCopy.errorCase(error, lastSync: nil)
            EmptyState(
                ErrorCopy.message(for: failure),
                symbol: ErrorCopy.symbol(for: failure),
                actionTitle: ErrorCopy.isRetryable(failure) ? CommonCopy.retry : nil,
                actionSymbol: "arrow.clockwise",
                action: { Task { await store.load(guide: guideID) } }
            )
        }
    }

    private var banner: SourceBanner? {
        guard case .failed(let error, _?) = state else { return nil }
        if error.isConnectivity { return SourceBanner(CommonCopy.offlineShort, symbol: "wifi.slash") }
        return SourceBanner.error(RecipesCopy.errorCase(error, lastSync: nil)) { Task { await store.load(guide: guideID) } }
    }

    // MARK: Actions

    private func openStepper(at step: Int?) {
        router.open(.recipes(.stepper(guideID: guideID, step: step)))
    }

    private func symbol(_ kind: GuideKind) -> String { kind == .guide ? "list.bullet.clipboard" : "frying.pan" }
    private func color(_ kind: GuideKind) -> Color { kind == .guide ? .hub.domainGuides : .hub.domainRecipes }
}

#Preview("Recette") {
    NavigationStack { RecipeOverviewView(guideID: "poulet-riz-brocoli") }
        .previewEnvironment()
}
