import HubCore
import HubDesign
import SwiftUI

/// The progress line (step / steps) and, unless they moved into the scroll area at large text
/// sizes, the chips.
struct RunnerHeader: View {
    let live: WorkoutEngine.Live
    var showsChips = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let index = live.run.index
        VStack(alignment: .leading, spacing: Spacing.m) {
            GeometryReader { proxy in
                Capsule()
                    .fill(Color.hub.runnerText.opacity(0.14))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(Color.hub.runnerText.opacity(0.85))
                            .frame(width: max(4, proxy.size.width * live.timeline.progress(at: index)))
                    }
            }
            .frame(height: 4)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: index)
            .accessibilityElement()
            .accessibilityLabel(RunnerCopy.string("runner.progress \(index + 1) \(live.timeline.count)"))
            if showsChips {
                RunnerChips(live: live)
            }
        }
    }
}

/// The chips: circuit, round, exercise.
struct RunnerChips: View {
    let live: WorkoutEngine.Live

    var body: some View {
        let index = live.run.index
        let shownIndex = live.timeline.focus(at: index).shown ?? index
        if let step = live.timeline[shownIndex] ?? live.timeline[index], let session = plan {
            FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.xs) {
                let circuit = session.circuits[step.circuit]
                if !circuit.name.isEmpty {
                    Chip(circuit.name, symbol: "repeat")
                }
                if circuit.rounds > 1 {
                    Chip(RunnerCopy.string("runner.chip.round \(step.round) \(circuit.rounds)"))
                }
                Chip(RunnerCopy.string("runner.chip.position \(position(of: step, in: session)) \(session.exerciseCount)"))
            }
        }
    }

    private var plan: SessionPlan? {
        live.guide.sessions.indices.contains(live.session) ? live.guide.sessions[live.session] : nil
    }

    private func position(of step: Timeline.Step, in session: SessionPlan) -> Int {
        session.circuits.prefix(step.circuit).reduce(0) { $0 + $1.exercises.count } + step.exercise + 1
    }
}

/// The `PhaseRing` with its centre: the phase and the clock, or on a reps step the count, its
/// unit and a small count-up chrono. The clock and the reps number scale with the ring.
struct RunnerRing: View {
    let live: WorkoutEngine.Live
    let diameter: CGFloat
    let frozen: Bool
    @Environment(WorkoutEngine.self) private var engine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false
    @State private var beatScale: CGFloat = 1
    /// The floors of the ring's small words, with Dynamic Type (U38): they grow with the text
    /// size, and shrinking to fit never takes them under `RunnerRing.smallest`.
    @ScaledMetric(relativeTo: .footnote) private var phaseFloor: CGFloat = 13
    @ScaledMetric(relativeTo: .subheadline) private var unitFloor: CGFloat = 14
    @ScaledMetric(relativeTo: .caption) private var chronoFloor: CGFloat = 12

    /// The smallest size a word of the ring is drawn at (DESIGN §14: 11 pt).
    static let smallest: CGFloat = 11

    /// The scale factor that keeps a word of `size` at `smallest` or more.
    static func floorScale(_ size: CGFloat) -> CGFloat { min(1, smallest / size) }

    private var phaseSize: CGFloat { max(phaseFloor, diameter * 0.058) }
    private var pausedSize: CGFloat { max(chronoFloor, diameter * 0.05) }
    private var unitSize: CGFloat { max(unitFloor, diameter * 0.065) }
    private var chronoSize: CGFloat { max(chronoFloor, diameter * 0.05) }

    private var step: Timeline.Step? { live.timeline[live.run.index] }
    private var kind: Timeline.Step.Kind { step?.kind ?? .prepare }
    private var isReps: Bool { step.map { !$0.isCountdown } ?? false }
    private var exercise: ExercisePlan? {
        guard let step, live.guide.sessions.indices.contains(live.session) else { return nil }
        return live.guide.sessions[live.session].exercise(of: step)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: frozen || engine.isPaused)) { context in
            PhaseRing(phase: kind, progress: frozen ? live.timeline.progress(at: live.run.index) : engine.elapsedFraction(at: context.date)) {
                center(at: context.date)
            }
            .opacity(isReps ? 0.95 : 1)
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(isReps && breathing && !reduceMotion && !frozen ? 1.02 : 1)
        .animation(isReps && !reduceMotion && !frozen ? HubMotion.breathe : .default, value: breathing)
        .animation(HubMotion.crossFade, value: kind)
        .onAppear { breathing = true }
        .onChange(of: engine.beat) { _, _ in beat() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.label)
        .accessibilityValue(engine.isPaused && !frozen ? "\(spokenValue), \(RunnerCopy.string("runner.paused"))" : spokenValue)
        .accessibilityAddTraits(.updatesFrequently)
    }

    @ViewBuilder private func center(at date: Date) -> some View {
        let paused = engine.isPaused && !frozen
        VStack(spacing: diameter * 0.02) {
            Text(kind.label)
                .font(.system(size: phaseSize, weight: .semibold))
                .textCase(.uppercase)
                .tracking(1.2)
                .foregroundStyle(Color.hub.runnerText.opacity(0.72))
                .lineLimit(1)
                .minimumScaleFactor(Self.floorScale(phaseSize))
            if isReps, let exercise {
                reps(exercise, at: date)
            } else {
                Text(Formatters.clock(engine.remaining(at: date) ?? 0))
                    .font(.hub.runnerClock(ringDiameter: diameter))
                    .foregroundStyle(Color.hub.runnerText.opacity(paused ? 0.55 : 1))
                    .scaleEffect(beatScale)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if paused {
                    Label(RunnerCopy.string("runner.paused"), systemImage: "pause.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.system(size: pausedSize, weight: .semibold))
                        .foregroundStyle(Color.hub.runnerText.opacity(0.8))
                        .padding(.horizontal, diameter * 0.04)
                        .padding(.vertical, diameter * 0.012)
                        .background(Color.hub.runnerText.opacity(0.12), in: .capsule)
                        .lineLimit(1)
                        .minimumScaleFactor(Self.floorScale(pausedSize))
                }
            }
        }
        .padding(diameter * 0.12)
    }

    @ViewBuilder private func reps(_ exercise: ExercisePlan, at date: Date) -> some View {
        let display = exercise.repsDisplay
        Text(display.value)
            .font(display.isCount
                ? .hub.runnerClock(ringDiameter: diameter, reps: true)
                : .system(size: diameter * 0.15, weight: .semibold, design: .rounded))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.5)
        if !display.unit.isEmpty {
            Text(display.unit)
                .font(.system(size: unitSize, weight: .medium))
                .foregroundStyle(Color.hub.runnerText.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(Self.floorScale(unitSize))
        }
        if let started = engine.stepStartedAt, !frozen {
            Text(Formatters.clock(date.timeIntervalSince(started).rounded(.down)))
                .font(.system(size: chronoSize, weight: .regular, design: .rounded).monospacedDigit())
                .foregroundStyle(Color.hub.runnerText.opacity(0.5))
                .padding(.top, diameter * 0.01)
        }
    }

    private var spokenValue: String {
        if isReps { return exercise?.amount ?? "" }
        let left = Int((engine.remaining(at: .now) ?? 0).rounded(.up))
        return RunnerCopy.spokenDuration(left)
    }

    private func beat() {
        guard !reduceMotion else { return }
        withAnimation(HubMotion.beat) { beatScale = 1.06 }
        Task {
            try? await Task.sleep(for: .milliseconds(90))
            withAnimation(HubMotion.beat) { beatScale = 1 }
        }
    }
}

/// The exercise on screen, or during a rest the one coming ("À suivre"): name, amount, load,
/// cue and image. A tap opens the exercise sheet.
struct ExerciseBlock: View {
    let live: WorkoutEngine.Live
    let roomy: Bool
    /// A line when the effort bar leaves little room: the name, then "À suivre" and the amount.
    var compact = false
    /// The compact line's name may wrap (in the scroll area at large text sizes).
    var wraps = false
    /// A wide window (the Mac): the name and the amount grow with it.
    var large = false
    let open: (ExerciseRef) -> Void

    var body: some View {
        let focus = live.timeline.focus(at: live.run.index)
        if let shown = focus.shown, let step = live.timeline[shown], let exercise = plan?.exercise(of: step) {
            Button { open(step.ref) } label: {
                if compact {
                    line(exercise, upcoming: focus.isUpcoming)
                } else {
                    card(exercise, upcoming: focus.isUpcoming)
                }
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityHint(RunnerCopy.string("runner.exercise.hint"))
        }
    }

    private var plan: SessionPlan? {
        live.guide.sessions.indices.contains(live.session) ? live.guide.sessions[live.session] : nil
    }

    private func card(_ exercise: ExercisePlan, upcoming: Bool) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .top, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    if upcoming {
                        Chip(RunnerCopy.string("runner.upcoming"), symbol: "arrow.forward", tone: .tint, size: .small)
                    }
                    Text(exercise.name)
                        .font(large ? .largeTitle.weight(.bold) : .title2.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    amountLine(exercise)
                    let cue = exercise.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cue.isEmpty {
                        Text(cue)
                            .font(.subheadline)
                            .foregroundStyle(Color.hub.runnerText.opacity(0.7))
                            .lineLimit(roomy ? 4 : 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !roomy, let image = exercise.imageName {
                    HubImage(image, cornerRadius: Radius.control, maxPixelSize: 300)
                        .frame(width: 72, height: 72)
                }
            }
            if roomy, let image = exercise.imageName {
                HubImage(image, cornerRadius: Radius.card, maxPixelSize: 1200)
                    .frame(maxWidth: .infinity)
                    .frame(height: 170)
            }
        }
        .padding(Spacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.hub.runnerText.opacity(0.07), in: .rect(cornerRadius: Radius.hero, style: .continuous))
        .overlay {
            RoundedRectangle.hub(Radius.hero).strokeBorder(Color.hub.runnerText.opacity(0.07), lineWidth: 1)
        }
        .contentShape(.rect(cornerRadius: Radius.hero))
    }

    private func line(_ exercise: ExercisePlan, upcoming: Bool) -> some View {
        let detail = ([upcoming ? RunnerCopy.string("runner.upcoming") : ""] + [exercise.amountAndLoad])
            .filter { !$0.isEmpty }
            .joined(separator: RunnerCopy.separator)
        return HStack(spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name)
                    .font(.headline)
                    .lineLimit(wraps ? 3 : 1)
                    .fixedSize(horizontal: false, vertical: wraps)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Color.hub.runnerText.opacity(0.7))
                        .lineLimit(wraps ? 2 : 1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if !wraps, let image = exercise.imageName {
                HubImage(image, cornerRadius: Radius.thumbnail, maxPixelSize: 200)
                    .frame(width: 40, height: 40)
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.hub.runnerText.opacity(0.07), in: .rect(cornerRadius: Radius.card, style: .continuous))
        .contentShape(.rect(cornerRadius: Radius.card))
    }

    private func amountLine(_ exercise: ExercisePlan) -> some View {
        FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.xs) {
            if !exercise.amount.isEmpty {
                Text(exercise.amount)
                    .font(large ? .title2.weight(.medium) : .body.weight(.medium))
                    .foregroundStyle(Color.hub.runnerText.opacity(0.88))
            }
            if !exercise.load.isEmpty {
                Chip(exercise.load, symbol: "scalemass")
            }
        }
    }
}

/// "Ensuite · Pompes · 30 s", or "Dernier exercice · On termine fort".
struct ThenLine: View {
    let live: WorkoutEngine.Live
    /// The line's size with Dynamic Type, for its floor (U38): shrinking never takes it under
    /// `RunnerRing.smallest`, whatever the text size.
    @ScaledMetric(relativeTo: .subheadline) private var lineSize: CGFloat = 15

    var body: some View {
        let focus = live.timeline.focus(at: live.run.index)
        Group {
            if let then = focus.then, let step = live.timeline[then], let exercise = plan?.exercise(of: step) {
                Label {
                    Text(RunnerCopy.string("runner.then \([exercise.name, exercise.amount].filter { !$0.isEmpty }.joined(separator: RunnerCopy.separator))"))
                } icon: {
                    Image(systemName: "arrow.turn.down.right")
                }
            } else if focus.shown != nil {
                Label(RunnerCopy.string("runner.last"), systemImage: "flag.checkered")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color.hub.runnerText.opacity(0.62))
        // One line that shrinks, never under 11 pt (U38), then truncates, so the transport
        // controls below never cut it.
        .lineLimit(1)
        .minimumScaleFactor(RunnerRing.floorScale(lineSize))
        .truncationMode(.tail)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var plan: SessionPlan? {
        live.guide.sessions.indices.contains(live.session) ? live.guide.sessions[live.session] : nil
    }
}

/// Previous (60 pt), the main button (84 pt) and next (60 pt). The main button is "Fait,
/// exercice suivant" on a reps step, pause or play otherwise. A long press (or a secondary
/// click) on next offers "Passer cet exercice" and, during a rest, "Ajouter 30 s de repos".
struct RunnerControls: View {
    let live: WorkoutEngine.Live
    let frozen: Bool
    @Environment(WorkoutEngine.self) private var engine

    private var step: Timeline.Step? { live.timeline[live.run.index] }
    private var isReps: Bool { step.map { $0.kind == .work && !$0.isCountdown } ?? false }

    var body: some View {
        HStack(spacing: Spacing.xxxl) {
            round(symbol: "backward.end.fill", label: RunnerCopy.string("runner.control.previous"), size: HubSize.runnerControl) {
                engine.previous()
            }
            .disabled(live.run.index == 0)
            main
            round(symbol: "forward.end.fill", label: RunnerCopy.string("runner.control.next"), size: HubSize.runnerControl) {
                engine.next()
            }
            .contextMenu { nextMenu }
            .accessibilityAction(named: RunnerCopy.string("runner.control.skip")) { engine.skip() }
            .accessibilityActions {
                if step?.kind.isRest == true {
                    Button(RunnerCopy.string("runner.control.add-rest")) { engine.addRest() }
                }
            }
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.vertical, Spacing.s)
        .background(.regularMaterial, in: .capsule)
        .overlay { Capsule().strokeBorder(Color.hub.runnerText.opacity(0.08), lineWidth: 1) }
        .disabled(frozen)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var nextMenu: some View {
        Button { engine.skip() } label: {
            Label(RunnerCopy.string("runner.control.skip"), systemImage: "forward")
        }
        if step?.kind.isRest == true {
            Button { engine.addRest() } label: {
                Label(RunnerCopy.string("runner.control.add-rest"), systemImage: "plus.circle")
            }
        }
    }

    private var main: some View {
        let symbol = isReps ? "checkmark" : (engine.isPaused ? "play.fill" : "pause.fill")
        let label = isReps
            ? RunnerCopy.string("runner.control.done")
            : RunnerCopy.string(engine.isPaused ? "runner.control.play" : "runner.control.pause")
        return Button {
            isReps ? engine.next() : engine.togglePause()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(Color.hub.runnerBackground)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: HubSize.runnerMainControl, height: HubSize.runnerMainControl)
                .background(Color.hub.runnerText, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(RunnerPressStyle())
        .keyboardShortcut(.space, modifiers: [])
        .accessibilityLabel(label)
    }

    private func round(symbol: String, label: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.hub.runnerText)
                .frame(width: size, height: size)
                .background(Color.hub.runnerText.opacity(0.12), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(RunnerPressStyle())
        .accessibilityLabel(label)
    }
}

/// A press that sinks a little, the runner's only button feedback besides haptics.
struct RunnerPressStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.35)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
