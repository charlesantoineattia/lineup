import HubAPI
import HubCore
import HubDesign
import HubStore
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// The cooking stepper (DESIGN §7.7): a full-screen cover (its own window on the Mac) that keeps
/// the screen awake. "Étape 3 sur 8", a segmented progress, the step's title and text in title2
/// for arm's length, its image and timer, then "Précédent" and "Suivant" (60 pt, half width
/// each). A horizontal swipe and ← → change step too. The step reached is saved per guide; the
/// last step's "Terminé" clears it, toasts "Bon appétit !" and closes. From 700 pt of width, the
/// step is on the left and the image, the timer and the checklist on the right (DESIGN §19.4).
struct CookingStepperView: View {
    let guideID: String
    let startStep: Int?
    @Environment(GuidesStore.self) private var store
    @Environment(TimerEngine.self) private var engine
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var chosen: Int?
    @State private var forward = true
    @State private var showsChecklist = false
    @State private var width = MeasuredWidth(wideFrom: 700)
    #if os(macOS)
    /// Keeps the display awake while the stepper is open.
    @State private var awake: (any NSObjectProtocol)?
    #endif

    private var state: Loadable<GuideResponse> { store.guides[guideID] ?? .empty }
    private var guide: Guide? { state.value?.guide }
    /// From the width alone: the height moves with the bars, and the checklist button below
    /// comes and goes with this value (`MeasuredWidth`).
    private var isWide: Bool { width.isWide && !typeSize.isAccessibilitySize }

    var body: some View {
        Group {
            if let guide, !guide.steps.isEmpty {
                stepper(guide)
            } else if guide != nil {
                EmptyState(RecipesCopy.noSteps, symbol: "list.number", placement: .center)
            } else if let error = state.error {
                EmptyState(
                    ErrorCopy.message(for: RecipesCopy.errorCase(error, lastSync: nil)),
                    symbol: ErrorCopy.symbol(for: RecipesCopy.errorCase(error, lastSync: nil)),
                    placement: .center,
                    actionTitle: CommonCopy.retry,
                    actionSymbol: "arrow.clockwise",
                    action: { Task { await store.load(guide: guideID) } }
                )
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.hubBackground)
        .measuresWidth($width)
        .navigationTitle(guide?.title ?? "")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(CommonCopy.close, systemImage: "xmark") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            if let guide, !guide.ingredients.isEmpty, !isWide {
                ToolbarItem(placement: .primaryAction) {
                    Button(RecipesCopy.checklistTitle(guide.kind), systemImage: "checklist") { showsChecklist = true }
                }
            }
        }
        .sheet(isPresented: $showsChecklist) {
            if let guide {
                NavigationStack { ChecklistSheet(guide: guide) }
            }
        }
        .task(id: guideID) { await store.load(guide: guideID) }
        .onAppear { keepAwake(true) }
        .onDisappear { keepAwake(false) }
    }

    // MARK: Layout

    private func current(in guide: Guide) -> Int {
        let wanted = chosen ?? startStep ?? engine.savedStep(for: guide.id) ?? 0
        return min(max(wanted, 0), guide.steps.count - 1)
    }

    @ViewBuilder
    private func stepper(_ guide: Guide) -> some View {
        let index = current(in: guide)
        let step = guide.steps[index]
        VStack(spacing: 0) {
            progress(guide, index: index)
                .padding(.horizontal, margin)
                .padding(.top, Spacing.s)
                .padding(.bottom, Spacing.l)
            Group {
                if isWide {
                    HStack(alignment: .top, spacing: Spacing.xxl) {
                        ScrollView { stepText(step, index: index).padding(.bottom, Spacing.xl) }
                            .frame(maxWidth: .infinity)
                        ScrollView {
                            VStack(alignment: .leading, spacing: Spacing.l) {
                                stepImage(step)
                                stepTimer(guide, step: step, index: index)
                                ChecklistCard(guide: guide)
                            }
                            .padding(.bottom, Spacing.xl)
                        }
                        .frame(width: min(420, width.value * 0.4))
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Spacing.xl) {
                            stepText(step, index: index)
                            stepImage(step)
                            stepTimer(guide, step: step, index: index)
                        }
                        .hubReadingWidth()
                        .padding(.bottom, Spacing.xl)
                    }
                }
            }
            .padding(.horizontal, margin)
            .id(index)
            .transition(stepTransition)
            .simultaneousGesture(swipe(guide, index: index))
            controls(guide, index: index)
        }
        // Opening at the first step is not cooking yet: the step is saved from the first move.
        .onAppear {
            if index > 0, engine.savedStep(for: guide.id) != index { engine.saveCooking(guideID: guide.id, step: index) }
        }
    }

    private func progress(_ guide: Guide, index: Int) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(RecipesCopy.stepPosition(index + 1, of: guide.steps.count))
                .font(.hub.number(.subheadline, weight: .semibold))
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
            HStack(spacing: Spacing.xs) {
                ForEach(guide.steps.indices, id: \.self) { i in
                    Capsule()
                        .fill(i <= index ? AnyShapeStyle(Color.hub.domainRecipes) : AnyShapeStyle(.quaternary))
                        .opacity(i < index ? 0.55 : 1)
                        .frame(height: 6)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 20)
                        .contentShape(.rect)
                        .onTapGesture { go(to: i, in: guide) }
                }
            }
            .accessibilityElement()
            .accessibilityLabel(RecipesCopy.progress)
            .accessibilityValue(RecipesCopy.stepPosition(index + 1, of: guide.steps.count))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: go(to: index + 1, in: guide)
                case .decrement: go(to: index - 1, in: guide)
                @unknown default: break
                }
            }
        }
        .frame(maxWidth: isWide ? .infinity : HubSize.readingWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private func stepText(_ step: GuideStep, index: Int) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if !step.title.isEmpty {
                Text(step.title)
                    .font(.system(titleStyle, design: .rounded, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(step.text)
                .font(textFont)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func stepImage(_ step: GuideStep) -> some View {
        if let image = step.imageName {
            HubImage(image, cornerRadius: Radius.card)
                .aspectRatio(4 / 3, contentMode: .fit)
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func stepTimer(_ guide: Guide, step: GuideStep, index: Int) -> some View {
        if step.hasTimer {
            TimerButton(
                guideID: guide.id,
                guideTitle: guide.title,
                step: index,
                seconds: step.timer,
                label: KitchenTimer.stepLabel(timerLabel: step.timerLabel, title: step.title, index: index),
                size: .large
            )
        }
    }

    private func controls(_ guide: Guide, index: Int) -> some View {
        let isLast = index == guide.steps.count - 1
        // At accessibility sizes the two words no longer fit side by side: the buttons stack.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.s))
            : AnyLayout(HStackLayout(spacing: Spacing.m))
        return layout {
            Button {
                go(to: index - 1, in: guide)
            } label: {
                Label(RecipesCopy.previous, systemImage: "chevron.backward")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: HubSize.stepperButton)
            }
            .buttonStyle(.bordered)
            .tint(Color.hub.tint)
            .disabled(index == 0)
            .keyboardShortcut(.leftArrow, modifiers: [])
            Button {
                isLast ? finish(guide) : go(to: index + 1, in: guide)
            } label: {
                Label(isLast ? RecipesCopy.finish : RecipesCopy.next, systemImage: isLast ? "checkmark" : "chevron.forward")
                    .labelStyle(TrailingIconLabelStyle(trailing: !isLast))
                    .font(.headline)
                    .kitchenProminentLabel()
                    .frame(maxWidth: .infinity, minHeight: HubSize.stepperButton)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.hub.domainRecipes)
            // → only moves on; on the last step Return finishes.
            .keyboardShortcut(isLast ? .defaultAction : KeyboardShortcut(.rightArrow, modifiers: []))
        }
        .buttonBorderShape(.roundedRectangle(radius: Radius.card))
        .padding(.horizontal, margin)
        .padding(.top, Spacing.m)
        .padding(.bottom, Spacing.m)
        .frame(maxWidth: isWide ? .infinity : HubSize.readingWidth + margin * 2)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) { Divider().opacity(0.6) }
    }

    /// The Mac's title2 is 17 pt: a stepper read from across the kitchen takes the next size up.
    private var titleStyle: Font.TextStyle {
        #if os(macOS)
        .largeTitle
        #else
        .title
        #endif
    }

    private var textFont: Font {
        #if os(macOS)
        .system(.title)
        #else
        .hub.stepText
        #endif
    }

    // MARK: Moving

    private var margin: CGFloat {
        #if os(macOS)
        Spacing.xxl
        #else
        Spacing.screenMargin
        #endif
    }

    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .offset(x: forward ? 16 : -16).combined(with: .opacity),
            removal: .opacity
        )
    }

    private func swipe(_ guide: Guide, index: Int) -> some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let dx = value.translation.width
                guard abs(dx) > 60, abs(dx) > abs(value.translation.height) * 1.5 else { return }
                dx < 0 ? go(to: index + 1, in: guide) : go(to: index - 1, in: guide)
            }
    }

    private func go(to target: Int, in guide: Guide) {
        let from = current(in: guide)
        guard guide.steps.indices.contains(target), target != from else { return }
        forward = target > from
        withAnimation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion)) {
            chosen = target
        }
        engine.saveCooking(guideID: guide.id, step: target)
        let step = guide.steps[target]
        AccessibilityNotification.Announcement(
            [RecipesCopy.stepPosition(target + 1, of: guide.steps.count), step.title].filter { !$0.isEmpty }.joined(separator: ", ")
        ).post()
    }

    private func finish(_ guide: Guide) {
        engine.finishCooking(guideID: guide.id)
        toasts.show(ToastItem(RecipesCopy.finishedToast(guide.kind), symbol: guide.kind == .guide ? "checkmark" : "fork.knife", symbolColor: .hub.domainRecipes))
        dismiss()
    }

    private func keepAwake(_ on: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = on
        #else
        if on, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated], reason: "Cooking stepper on screen")
        } else if !on, let activity = awake {
            ProcessInfo.processInfo.endActivity(activity)
            awake = nil
        }
        #endif
    }
}

/// "Suivant ›": the chevron after the word.
struct TrailingIconLabelStyle: LabelStyle {
    let trailing: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Spacing.s) {
            if trailing {
                configuration.title
                configuration.icon
            } else {
                configuration.icon
                configuration.title
            }
        }
    }
}

#Preview("Pas à pas") {
    NavigationStack { CookingStepperView(guideID: "poulet-riz-brocoli", startStep: 1) }
        .previewEnvironment()
}
