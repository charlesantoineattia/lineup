import HubAPI
import HubCore
import HubDesign
import SwiftUI

/// The Bilan (DESIGN §7.4), pushed inside the runner's cover when the run ends: what was done
/// and how it felt, then "Enregistrer" or "Ne pas enregistrer". Both clear the saved run and go
/// back to the programme. Taller than wide it is one column of 680 pt at most; wider than tall
/// the circuits sit on the left and the feeling, the notes and the buttons on the right.
struct BilanScreen: View {
    let close: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(WorkoutEngine.self) private var engine
    @Environment(GuidesStore.self) private var guides
    @Environment(LogsStore.self) private var logs
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var model: BilanModel
    @State private var confirmingDiscard = false
    @State private var rating: BilanModel.Pending?

    init(finished: WorkoutEngine.Finished, close: @escaping () -> Void) {
        self.close = close
        _model = State(initialValue: BilanModel(finished: finished))
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width > proxy.size.height, proxy.size.width >= 700, !typeSize.isAccessibilitySize {
                // One scroll container: two would each draw their own edge band under the toolbar.
                ScrollView {
                    HStack(alignment: .top, spacing: Spacing.xxl) {
                        VStack(alignment: .leading, spacing: Spacing.section) {
                            header
                            pendingSection
                            circuits
                        }
                        VStack(alignment: .leading, spacing: Spacing.section) {
                            feelingAndNotes
                            actions
                        }
                        .frame(width: min(420, proxy.size.width * 0.4))
                    }
                    .padding(.vertical, Spacing.l)
                    .padding(.horizontal, Spacing.xl)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.section) {
                        header
                        pendingSection
                        circuits
                        feelingAndNotes
                        actions
                    }
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.vertical, Spacing.l)
                    .hubReadingWidth()
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        #if os(macOS)
        .scrollEdgeEffectHidden(true, for: .top)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
        .background { RunnerBackground(kind: model.finished.outcome == .completed ? .rest : .prepare) }
        .foregroundStyle(Color.hub.runnerText)
        .navigationTitle("")
        .navigationBarBackButtonHidden(true)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await save() }
                } label: {
                    Label(RunnerCopy.string("bilan.save"), systemImage: "checkmark")
                }
                .disabled(model.phase == .saving)
            }
        }
        .confirmationDialog(RunnerCopy.string("bilan.discard.title"), isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button(RunnerCopy.string("bilan.discard.confirm"), role: .destructive) { discard() }
            Button(RunnerCopy.string("bilan.discard.keep"), role: .cancel) {}
        }
        .sheet(item: $rating) { target in effortSheet(target) }
        .task {
            if case .mock = app.mode, RunnerDemo.savesAtOnce { await save() }
        }
        .tint(Color.hub.tint)
        .sensoryFeedback(.warning, trigger: confirmingDiscard) { _, shown in shown }
    }

    // MARK: Sections

    private var header: some View {
        BilanHeader(model: model)
    }

    @ViewBuilder private var pendingSection: some View {
        let pending = model.pending
        if !pending.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(alignment: .firstTextBaseline) {
                    Text(RunnerCopy.string("bilan.to-rate"))
                        .font(.title3.weight(.semibold))
                    Text(verbatim: "\(pending.count)")
                        .font(.hub.number(.subheadline))
                        .foregroundStyle(Color.hub.runnerBackground)
                        .padding(.horizontal, Spacing.s)
                        .background(Color.hub.runnerText.opacity(0.85), in: .capsule)
                        .accessibilityHidden(true)
                }
                VStack(spacing: Spacing.l) {
                    ForEach(pending) { item in
                        PendingRatingRow(title: pendingTitle(item)) { rpe in
                            withAnimation(HubMotion.adapted(HubMotion.rowClear, reduceMotion: reduceMotion)) {
                                rate(item, rpe: rpe, note: model.effort(circuit: item.circuit, exercise: item.exercise, round: item.round)?.note ?? "")
                            }
                            app.haptics.play(.effortSaved)
                        }
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                    }
                }
                Text(RunnerCopy.string("bilan.to-rate.footer"))
                    .font(.footnote)
                    .foregroundStyle(Color.hub.runnerText.opacity(0.55))
            }
            .bilanCard()
        }
    }

    private var circuits: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            ForEach(Array(model.draft.circuits.enumerated()), id: \.offset) { c, circuit in
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text(circuit.name.isEmpty ? RunnerCopy.string("runner.outline.circuit \(c + 1)") : circuit.name)
                        .font(.title3.weight(.semibold))
                    Stepper(value: Binding(
                        get: { model.draft.circuits[c].roundsDone },
                        set: { model.draft.circuits[c].roundsDone = min(max($0, 0), circuit.roundsPlanned) }
                    ), in: 0...circuit.roundsPlanned) {
                        HStack {
                            Text(RunnerCopy.string("bilan.rounds \(circuit.roundsPlanned)"))
                            Spacer(minLength: Spacing.s)
                            Text(verbatim: "\(circuit.roundsDone)")
                                .font(.hub.number(.body))
                                .contentTransition(.numericText(value: Double(circuit.roundsDone)))
                        }
                    }
                    .sensoryFeedback(.selection, trigger: circuit.roundsDone)
                    if model.hasUncountedRatings(circuit: c) {
                        Label(RunnerCopy.string("bilan.uncounted"), systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(Color.hub.runnerText.opacity(0.7))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(Array(circuit.exercises.enumerated()), id: \.offset) { e, exercise in
                        Divider().overlay(Color.hub.runnerText.opacity(0.08))
                        exerciseRow(c, e, exercise, roundsDone: circuit.roundsDone)
                    }
                }
                .bilanCard()
            }
        }
    }

    private func exerciseRow(_ c: Int, _ e: Int, _ exercise: LoggedExercise, roundsDone: Int) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Toggle(isOn: Binding(
                get: { model.draft.circuits[c].exercises[e].done },
                set: { model.draft.circuits[c].exercises[e].done = $0 }
            )) {
                Text(exercise.name)
                    .font(.body.weight(.semibold))
                    .strikethrough(!exercise.done)
                    .foregroundStyle(Color.hub.runnerText.opacity(exercise.done ? 1 : 0.5))
            }
            .tint(Color.hub.tint)
            .accessibilityHint(RunnerCopy.string("bilan.exercise.done"))
            if exercise.done {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.m) { fields(c, e, exercise) }
                    VStack(spacing: Spacing.s) { fields(c, e, exercise) }
                }
                let lastRound = max(roundsDone, exercise.efforts.map(\.round).max() ?? 0)
                if lastRound > 0 {
                    FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.s) {
                        ForEach(1...lastRound, id: \.self) { round in
                            let effort = exercise.efforts.effort(round: round)
                            Button {
                                rating = BilanModel.Pending(circuit: c, exercise: e, round: round)
                            } label: {
                                EffortPill(round: round, rpe: effort?.rpe, hasNote: !(effort?.note.isEmpty ?? true))
                                    .hubTouchTarget(width: false)
                            }
                            .buttonStyle(.plain)
                            .opacity(round > roundsDone ? 0.5 : 1)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func fields(_ c: Int, _ e: Int, _ exercise: LoggedExercise) -> some View {
        BilanField(title: RunnerCopy.string("bilan.exercise.reps"), text: Binding(
            get: { model.draft.circuits[c].exercises[e].reps },
            set: { model.setReps($0, circuit: c, exercise: e) }))
        BilanField(title: RunnerCopy.string("bilan.exercise.load"), text: Binding(
            get: { model.draft.circuits[c].exercises[e].load },
            set: { model.setLoad($0, circuit: c, exercise: e) }))
    }

    private var feelingAndNotes: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text(WorkoutCopy.feelingLabel)
                    .font(.title3.weight(.semibold))
                FeelingPicker(selection: $model.feeling)
            }
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text(RunnerCopy.string("bilan.notes"))
                    .font(.title3.weight(.semibold))
                TextField(RunnerCopy.string("bilan.notes.placeholder"), text: $model.notes, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(3...8)
                    .padding(Spacing.m)
                    .background(Color.hub.runnerText.opacity(0.08), in: .rect(cornerRadius: Radius.control, style: .continuous))
                if model.notes.count > BilanModel.notesLimit - 200 {
                    Text(verbatim: "\(model.notes.count)/\(BilanModel.notesLimit)")
                        .font(.hub.meta)
                        .foregroundStyle(Color.hub.runnerText.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .bilanCard()
    }

    private var actions: some View {
        VStack(spacing: Spacing.m) {
            if case .failed(let error) = model.phase {
                SourceBanner.error(error.runnerErrorCase) { Task { await save() } }
            }
            Button {
                Task { await save() }
            } label: {
                HStack(spacing: Spacing.s) {
                    if model.phase == .saving {
                        ProgressView().tint(Color.hub.onTint)
                    } else {
                        Image(systemName: "checkmark")
                    }
                    Text(RunnerCopy.string("bilan.save"))
                }
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(Color.hub.tint)
            .disabled(model.phase == .saving)
            .keyboardShortcut("s", modifiers: .command)
            Button(role: .destructive) {
                confirmingDiscard = true
            } label: {
                Text(RunnerCopy.string("bilan.discard"))
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: HubSize.touchTarget)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Color.hub.runnerText.opacity(0.7))
            .disabled(model.phase == .saving)
        }
    }

    // MARK: Effort sheet

    @ViewBuilder private func effortSheet(_ target: BilanModel.Pending) -> some View {
        let circuit = model.draft.circuits[target.circuit]
        let exercise = circuit.exercises[target.exercise]
        let current = model.effort(circuit: target.circuit, exercise: target.exercise, round: target.round)
        EffortSheet(
            title: RunnerCopy.effortTitle(exercise.name, round: target.round, of: circuit.roundsPlanned),
            rpe: current?.rpe,
            note: current?.note ?? "",
            onSave: { rpe, note in rate(target, rpe: rpe, note: note) },
            onClear: current == nil ? nil : { rate(target, rpe: nil, note: "") }
        )
        .presentationDetents([.medium, .large])
        .runnerSheet()
    }

    private func pendingTitle(_ item: BilanModel.Pending) -> String {
        let name = model.draft.circuits[item.circuit].exercises[item.exercise].name
        return RunnerCopy.string("bilan.to-rate.row \(name) \(item.round)")
    }

    private func rate(_ item: BilanModel.Pending, rpe: Int?, note: String) {
        model.rate(circuit: item.circuit, exercise: item.exercise, round: item.round, rpe: rpe, note: note)
        engine.rate(item.ref, round: item.round, rpe: rpe, note: note)
    }

    // MARK: Ending

    private func save() async {
        let guideID = model.finished.guide.id
        let day = LocalDay(model.finished.run.startedAt, in: .current)
        switch await model.save(with: app.repository) {
        case .sent:
            app.haptics.play(.success)
            toasts.show(ToastItem(RunnerCopy.string("bilan.saved"), symbol: "checkmark", symbolColor: Color.hub.statusOk, duration: 3))
        case .queued:
            toasts.show(ToastItem(RunnerCopy.string(RunnerCopy.isMac ? "bilan.queued.mac" : "bilan.queued.phone"), symbol: "arrow.triangle.2.circlepath", duration: 5))
        case .failed:
            app.haptics.play(.error)
            return
        }
        engine.discard()
        close()
        Task {
            await logs.refresh(week: day)
            await guides.load(guide: guideID)
        }
    }

    private func discard() {
        engine.discard()
        close()
    }
}

/// "Bravo !" with the ring that closes and pulses once, or "Séance arrêtée · Bilan"; the total
/// duration and the session as chips.
private struct BilanHeader: View {
    let model: BilanModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var closed = false
    @State private var pulse: CGFloat = 1

    private var completed: Bool { model.finished.outcome == .completed }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.l)) : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.l))
        layout {
            ring
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(RunnerCopy.string(completed ? "bilan.kicker.completed" : "bilan.kicker.stopped"))
                    .font(.hub.kicker)
                    .foregroundStyle(Color.hub.runnerText.opacity(0.62))
                Text(RunnerCopy.string(completed ? "bilan.title.completed" : "bilan.title.stopped"))
                    .font(.hub.rootTitle(rounded: true))
                    .accessibilityAddTraits(.isHeader)
                FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.xs) {
                    Chip(Formatters.duration(Int(model.duration.rounded())), symbol: "timer")
                    if !model.draft.session.isEmpty {
                        Chip(model.draft.session, symbol: "figure.strengthtraining.traditional")
                    }
                    Chip(model.finished.guide.title, symbol: "list.bullet.clipboard")
                }
                .padding(.top, Spacing.xs)
            }
        }
        .padding(.top, Spacing.s)
    }

    private var ring: some View {
        let target = completed ? 1 : model.finished.timeline.progress(at: model.finished.run.index)
        return PhaseRing(phase: .work, progress: closed ? target : max(0, target - 0.18), lineWidth: 7) {
            Image(systemName: completed ? "checkmark" : "flag.fill")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Color.hub.runnerText)
        }
        .frame(width: 96, height: 96)
        .scaleEffect(pulse)
        .accessibilityHidden(true)
        .task {
            guard !closed else { return }
            if reduceMotion {
                closed = true
                return
            }
            withAnimation(.easeOut(duration: 0.6)) { closed = true }
            guard completed else { return }
            try? await Task.sleep(for: .milliseconds(600))
            withAnimation(HubMotion.pulse) { pulse = 1.04 }
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(HubMotion.pulse) { pulse = 1 }
        }
    }
}

/// One round of "À noter": "Squat gobelet · Tour 2" over a 44 pt track; one tap rates it.
private struct PendingRatingRow: View {
    let title: String
    let rate: (Int) -> Void
    @State private var value: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.hub.runnerText.opacity(0.85))
            EffortTrack(value: $value) { rpe in rate(rpe) }
                .trackHeight(HubSize.touchTarget)
                .inScrollView()
                .accessibilityLabel(title)
        }
    }
}

/// A labelled text field of the Bilan: "Reps", "Charge".
private struct BilanField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.hub.runnerText.opacity(0.55))
            TextField(title, text: $text)
                .textFieldStyle(.plain)
                .font(.body)
                .padding(.horizontal, Spacing.m)
                .frame(minHeight: HubSize.touchTarget)
                .background(Color.hub.runnerText.opacity(0.08), in: .rect(cornerRadius: Radius.control, style: .continuous))
                .accessibilityLabel(title)
        }
        .frame(maxWidth: .infinity)
    }
}

extension View {
    /// A card of the always-dark Bilan: a lifted fill, no shadow.
    fileprivate func bilanCard() -> some View {
        padding(Spacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.hub.runnerText.opacity(0.06), in: .rect(cornerRadius: Radius.card, style: .continuous))
            .overlay { RoundedRectangle.hub(Radius.card).strokeBorder(Color.hub.runnerText.opacity(0.06), lineWidth: 1) }
    }
}
