import HubCore
import HubDesign
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The runner (DESIGN §7.3). Taller than wide: the ring, then the exercise, then the effort bar
/// and the controls at the bottom. Wider than tall (the Duo unfolded in landscape, the Mac
/// window): the ring on the left, everything else on the right. The layout reads only the size
/// of its container and the text size.
struct RunnerScreen: View {
    let live: WorkoutEngine.Live
    /// Shown under the Bilan once the run ended: nothing moves or answers.
    let frozen: Bool
    let close: () -> Void

    @Environment(WorkoutEngine.self) private var engine
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmingEnd = false
    @State private var showsOutline = false
    @State private var exerciseSheet: ExerciseSheetItem?
    @State private var effortSheet = false
    /// One line of the exercise's name in the compact line, at the current text size.
    @ScaledMetric(relativeTo: .headline) private var nameLine: CGFloat = 22
    /// "À suivre · 10 par bras" under it.
    @ScaledMetric(relativeTo: .subheadline) private var detailLine: CGFloat = 20

    private var index: Int { live.run.index }
    private var step: Timeline.Step? { live.timeline[index] }
    private var kind: Timeline.Step.Kind { step?.kind ?? .prepare }
    private var session: SessionPlan? {
        live.guide.sessions.indices.contains(live.session) ? live.guide.sessions[live.session] : nil
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Group {
                if size.width > size.height * 1.08 {
                    landscape(size)
                } else {
                    portrait(size)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .background { RunnerBackground(kind: kind) }
        .foregroundStyle(Color.hub.runnerText)
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        #else
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
        .toolbar { if !frozen { toolbar } }
        .background { if !frozen { keyboardShortcuts } }
        .confirmationDialog(RunnerCopy.string("runner.end.title"), isPresented: $confirmingEnd, titleVisibility: .visible) {
            Button(RunnerCopy.string("runner.end.confirm")) { engine.finish() }
            Button(RunnerCopy.string("runner.end.continue"), role: .cancel) {}
        }
        .sheet(isPresented: $showsOutline) {
            RunnerOutlineSheet(live: live) { engine.jump(to: $0) }
                .presentationDetents([.medium, .large])
                .runnerSheet()
        }
        .sheet(item: $exerciseSheet) { item in
            let ref = item.ref
            if let session, let exercise = session.exercise(at: ref) {
                RunnerExerciseSheet(exercise: exercise, circuit: session.circuits[ref.circuit])
                    .presentationDetents([.medium, .large])
                    .runnerSheet()
            }
        }
        .sheet(isPresented: $effortSheet) { effortSheetContent }
        .onChange(of: index) { _, new in announce(step: new) }
        .onChange(of: engine.beat) { _, _ in announceCountdown() }
        .onChange(of: engine.tenSecondsLeft) { _, _ in
            AccessibilityNotification.Announcement(RunnerCopy.spokenDuration(10)).post()
        }
        .onAppear {
            keepAwake(true)
            if case .mock = app.mode, !frozen {
                switch RunnerDemo.sheet {
                case "effort": effortSheet = engine.prompt != nil
                case "end": confirmingEnd = true
                case "outline": showsOutline = true
                case "exercise": exerciseSheet = live.timeline.focus(at: index).shown.flatMap { live.timeline[$0] }.map { ExerciseSheetItem(ref: $0.ref) }
                default: break
                }
            }
        }
        .onDisappear { keepAwake(false) }
    }

    // MARK: Layouts

    /// The ring takes the room it needs first (up to its full size), then the exercise gets
    /// the rest, never less than one line of its name.
    private func portrait(_ size: CGSize) -> some View {
        let promptUp = engine.prompt != nil && !frozen
        let large = typeSize.isAccessibilitySize
        let base = min(size.width * 0.74, 330, size.height * 0.42)
        // At accessibility sizes the clock keeps its full size and the exercise scrolls instead.
        let ringMax = promptUp && !large ? min(base, size.height * 0.30) : base
        let roomy = size.height - ringMax > 470
        return VStack(spacing: 0) {
            RunnerHeader(live: live, showsChips: !large)
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.top, Spacing.xs)
            ringSlot(maxDiameter: ringMax)
                .layoutPriority(1)
            middle(roomy: roomy && !promptUp)
            bottom
        }
        .animation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion), value: promptUp)
    }

    private func ringSlot(maxDiameter: CGFloat) -> some View {
        let minimum = min(120, maxDiameter)
        return GeometryReader { proxy in
            let diameter = max(minimum, min(maxDiameter, proxy.size.height - 2 * Spacing.m))
            RunnerRing(live: live, diameter: diameter, frozen: frozen)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(minHeight: minimum + 2 * Spacing.m, maxHeight: maxDiameter + 2 * Spacing.m)
    }

    /// The progress line across the top, the ring on the left, the exercise and the controls
    /// on the right. On a wide Mac window the exercise grows with it.
    private func landscape(_ size: CGSize) -> some View {
        #if os(macOS)
        let cap: CGFloat = 440
        let topInset = Spacing.l
        #else
        let cap: CGFloat = 330
        let topInset = Spacing.s
        #endif
        let large = typeSize.isAccessibilitySize
        let diameter = min(size.width * 0.4, size.height * 0.72, cap)
        return VStack(alignment: .leading, spacing: Spacing.m) {
            RunnerHeader(live: live, showsChips: !large)
                .padding(.top, topInset)
            HStack(spacing: Spacing.xxl) {
                RunnerRing(live: live, diameter: diameter, frozen: frozen)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 0) {
                    middle(roomy: size.height > 560 && engine.prompt == nil, wide: RunnerCopy.isMac && size.width >= 900)
                    bottom
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, Spacing.xl)
    }

    /// The exercise and "Ensuite", centred in the room left. When they do not fit, and always
    /// at accessibility sizes, a scroll area with the exercise's name first, then "Ensuite" and
    /// the chips, so the ring and the controls never move.
    @ViewBuilder private func middle(roomy: Bool, wide: Bool = false) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                scrollArea(chips: true)
            } else {
                ViewThatFits(in: .vertical) {
                    exercise(roomy: roomy, large: wide)
                        .frame(maxHeight: .infinity)
                    exercise(roomy: false, large: wide)
                        .frame(maxHeight: .infinity)
                    exercise(roomy: false, compact: true)
                        .frame(maxHeight: .infinity)
                    scrollArea(chips: false)
                }
            }
        }
        .frame(minHeight: max(72, nameLine + (typeSize.isAccessibilitySize ? detailLine : 0) + 2 * Spacing.m + 2 * Spacing.s))
    }

    private func scrollArea(chips: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                ExerciseBlock(live: live, roomy: false, compact: true, wraps: true) { ref in exerciseSheet = ExerciseSheetItem(ref: ref) }
                ThenLine(live: live)
                    .padding(.horizontal, Spacing.xs)
                if chips {
                    RunnerChips(live: live)
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.s)
        }
        .scrollBounceBehavior(.basedOnSize)
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: Spacing.m)
            }
        }
    }

    private func exercise(roomy: Bool, compact: Bool = false, large: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: compact ? Spacing.s : Spacing.m) {
            ExerciseBlock(live: live, roomy: roomy, compact: compact, large: large) { ref in exerciseSheet = ExerciseSheetItem(ref: ref) }
                .id(live.timeline.focus(at: index).shown ?? -1)
                .transition(blockTransition)
            if !compact {
                ThenLine(live: live)
                    .padding(.horizontal, Spacing.xs)
            }
        }
        .padding(.horizontal, Spacing.screenMargin)
        .padding(.vertical, Spacing.s)
        .animation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion), value: live.timeline.focus(at: index).shown)
    }

    private var bottom: some View {
        VStack(spacing: Spacing.m) {
            if let prompt = engine.prompt, !frozen {
                EffortBar(prompt: prompt, live: live) { effortSheet = true }
                    .padding(.horizontal, Spacing.screenMargin)
                    .transition(HubMotion.slide(edge: .bottom, reduceMotion: reduceMotion))
            }
            RunnerControls(live: live, frozen: frozen)
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.bottom, Spacing.s)
        }
        .fixedSize(horizontal: false, vertical: true)
        .animation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion), value: engine.prompt?.step)
    }

    private var blockTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .offset(x: 16).combined(with: .opacity),
                removal: .offset(x: -16).combined(with: .opacity))
    }

    // MARK: Bars and sheets

    #if os(macOS)
    private static let endPlacement = ToolbarItemPlacement.navigation
    private static let toolsPlacement = ToolbarItemPlacement.automatic
    #else
    private static let endPlacement = ToolbarItemPlacement.cancellationAction
    private static let toolsPlacement = ToolbarItemPlacement.primaryAction
    #endif

    /// "Fin" leading; the outline and the sound toggle trailing (DESIGN §7.3).
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: Self.endPlacement) {
            Button {
                confirmingEnd = true
            } label: {
                Label(RunnerCopy.string("runner.end"), systemImage: "xmark")
            }
            .keyboardShortcut(.cancelAction)
        }
        #if os(macOS)
        ToolbarSpacer(.flexible)
        #endif
        ToolbarItemGroup(placement: Self.toolsPlacement) {
            Button {
                showsOutline = true
            } label: {
                Label(RunnerCopy.string("runner.outline"), systemImage: "list.bullet")
            }
            Button {
                engine.setSound(!engine.soundOn)
            } label: {
                Label(
                    RunnerCopy.string(engine.soundOn ? "runner.sound.mute" : "runner.sound.unmute"),
                    systemImage: engine.soundOn ? "speaker.wave.2" : "speaker.slash")
                    .contentTransition(.symbolEffect(.replace))
            }
        }
    }

    @ViewBuilder private var effortSheetContent: some View {
        if let prompt = engine.prompt, let exercise = session?.exercise(at: prompt.ref) {
            let current = engine.effort(prompt.ref, round: prompt.round)
            EffortSheet(
                title: RunnerCopy.effortTitle(exercise.name, round: prompt.round, of: roundsPlanned(prompt.ref)),
                rpe: current?.rpe,
                note: current?.note ?? ""
            ) { rpe, note in
                engine.ratePrompt(rpe: rpe, note: note)
            }
            .presentationDetents([.medium, .large])
            .runnerSheet()
        }
    }

    private func roundsPlanned(_ ref: ExerciseRef) -> Int {
        guard let session, session.circuits.indices.contains(ref.circuit) else { return 1 }
        return max(1, session.circuits[ref.circuit].rounds)
    }

    /// Space, ← → and the digits of DESIGN §3.4 (Esc is "Fin" in the toolbar).
    private var keyboardShortcuts: some View {
        ZStack {
            Button("") { engine.previous() }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { engine.next() }.keyboardShortcut(.rightArrow, modifiers: [])
            if engine.prompt != nil {
                ForEach(0..<10, id: \.self) { digit in
                    Button("") {
                        if let rpe = EffortScale.rpe(forDigit: digit) { engine.ratePrompt(rpe: rpe) }
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(digit))), modifiers: [])
                }
            }
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    // MARK: VoiceOver and the screen

    private func announce(step index: Int) {
        guard let step = live.timeline[index] else { return }
        var parts = [step.kind.label]
        if step.kind == .work, let exercise = session?.exercise(of: step) {
            parts.append(exercise.name)
        }
        AccessibilityNotification.Announcement(parts.joined(separator: ", ")).post()
    }

    private func announceCountdown() {
        guard let left = engine.remaining(at: .now) else { return }
        AccessibilityNotification.Announcement(String(Int(left.rounded(.up)))).post()
    }

    private func keepAwake(_ on: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = on && !frozen
        #endif
    }
}

extension View {
    /// A sheet over the runner or the Bilan: dark and opaque, so the ring, the track and the
    /// controls do not bleed through its rows at the medium detent.
    func runnerSheet() -> some View {
        environment(\.colorScheme, .dark)
            .presentationBackground(Color.hub.runnerBackground)
    }
}

/// The exercise whose sheet is open.
struct ExerciseSheetItem: Identifiable, Hashable {
    let ref: ExerciseRef
    var id: String { ref.description }
}

/// The runner's background: `runner.bg` with a radial wash of the phase colour at 12%, which
/// cross-fades in 400 ms.
struct RunnerBackground: View {
    let kind: Timeline.Step.Kind

    var body: some View {
        ZStack {
            Color.hub.runnerBackground
            GeometryReader { proxy in
                RadialGradient(
                    colors: [kind.tone.opacity(0.12), kind.tone.opacity(0)],
                    center: UnitPoint(x: 0.5, y: 0.28),
                    startRadius: 0,
                    endRadius: max(proxy.size.width, proxy.size.height) * 0.75)
            }
            .id(kind.isRest ? "rest" : kind.rawValue)
            .transition(.opacity)
        }
        .animation(HubMotion.crossFade, value: kind.isRest ? "rest" : kind.rawValue)
        .ignoresSafeArea()
    }
}
