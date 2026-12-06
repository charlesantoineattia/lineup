import HubAPI
import HubCore
import HubDesign
import SwiftUI

/// The session outline (`list.bullet`): every step by circuit and round, the current one
/// marked; a tap jumps to it.
struct RunnerOutlineSheet: View {
    let live: WorkoutEngine.Live
    let jump: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    private struct Group: Identifiable {
        let circuit: Int
        let round: Int
        let steps: [Int]
        var id: String { "\(circuit):\(round)" }
    }

    private var session: SessionPlan? {
        live.guide.sessions.indices.contains(live.session) ? live.guide.sessions[live.session] : nil
    }

    private var groups: [Group] {
        var result: [Group] = []
        for (i, step) in live.timeline.steps.enumerated() {
            if let last = result.last, last.circuit == step.circuit, last.round == step.round {
                result[result.count - 1] = Group(circuit: last.circuit, round: last.round, steps: last.steps + [i])
            } else {
                result.append(Group(circuit: step.circuit, round: step.round, steps: [i]))
            }
        }
        return result
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                List {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.steps, id: \.self) { index in
                                row(index)
                            }
                        } header: {
                            Text(header(group))
                        }
                    }
                }
                .onAppear { reader.scrollTo(live.run.index, anchor: .center) }
            }
            .navigationTitle(RunnerCopy.string("runner.outline"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label(CommonCopy.close, systemImage: "xmark") }
                }
            }
        }
    }

    private func header(_ group: Group) -> String {
        guard let session, session.circuits.indices.contains(group.circuit) else { return "" }
        let circuit = session.circuits[group.circuit]
        let name = circuit.name.isEmpty ? RunnerCopy.string("runner.outline.circuit \(group.circuit + 1)") : circuit.name
        return circuit.rounds > 1 ? "\(name)\(RunnerCopy.separator)\(RunnerCopy.string("runner.chip.round \(group.round) \(circuit.rounds)"))" : name
    }

    private func row(_ index: Int) -> some View {
        let step = live.timeline.steps[index]
        let isCurrent = index == live.run.index
        let isDone = live.run.done.contains(index)
        return Button {
            jump(index)
            dismiss()
        } label: {
            HStack(spacing: Spacing.m) {
                Circle()
                    .fill(step.kind.tone)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(step))
                        .font(step.kind == .work ? .body.weight(isCurrent ? .semibold : .regular) : .subheadline)
                        .foregroundStyle(step.kind == .work ? .primary : .secondary)
                    if step.kind == .work, let exercise = session?.exercise(of: step), !exercise.amountAndLoad.isEmpty {
                        Text(exercise.amountAndLoad)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: Spacing.s)
                if isCurrent {
                    Chip(RunnerCopy.string("runner.outline.current"), tone: .tint, size: .small)
                } else if isDone {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Color.hub.statusOkText)
                        .accessibilityLabel(RunnerCopy.string("runner.outline.done"))
                }
            }
            .frame(minHeight: HubSize.touchTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .id(index)
        .listRowBackground(isCurrent ? Color.hub.tint.opacity(0.16) : nil)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func title(_ step: Timeline.Step) -> String {
        if step.kind == .work { return session?.exercise(of: step)?.name ?? step.kind.label }
        return "\(step.kind.label)\(RunnerCopy.separator)\(Formatters.duration(step.seconds))"
    }
}

/// The exercise sheet of the runner: the picture, what to do and the cues.
struct RunnerExerciseSheet: View {
    let exercise: ExercisePlan
    let circuit: CircuitPlan
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    if let image = exercise.imageName {
                        HubImage(image, contentMode: .fit, cornerRadius: Radius.card, accessibilityLabel: exercise.name)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 180, maxHeight: 320)
                    }
                    Text(exercise.name)
                        .font(.title2.weight(.bold))
                    FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.xs) {
                        if !exercise.amount.isEmpty { Chip(exercise.amount, symbol: "number") }
                        if !exercise.load.isEmpty { Chip(exercise.load, symbol: "scalemass") }
                        if let rest = exercise.rest ?? (circuit.restBetweenExercises > 0 ? circuit.restBetweenExercises : nil) {
                            Chip(RunnerCopy.string("runner.exercise.rest \(Formatters.duration(rest))"), symbol: "pause.circle")
                        }
                    }
                    let text = exercise.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty {
                        Text(text)
                            .font(.body)
                            .textSelection(.enabled)
                    }
                    let circuitName = circuit.name.isEmpty ? RunnerCopy.string("runner.outline.circuit \(1)") : circuit.name
                    Text(RunnerCopy.string("runner.exercise.in \(circuitName + RunnerCopy.separator + RunnerCopy.string("runner.rounds \(circuit.rounds)"))"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(Spacing.screenMargin)
                .frame(maxWidth: HubSize.readingWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(exercise.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label(CommonCopy.close, systemImage: "xmark") }
                }
            }
        }
    }
}

/// What the cover shows before the run starts, or when it cannot: a quiet ring while the
/// programme loads (no spinner page), else one sentence with at most one action.
struct RunnerStatusView: View {
    enum State: Equatable {
        case loading
        case failed(APIError)
        case noProgramme
        case missingSession
        case nothingToRate
    }

    let state: State
    let close: () -> Void
    let retry: @MainActor () -> Void

    var body: some View {
        GeometryReader { proxy in
            let diameter = min(proxy.size.width * 0.6, proxy.size.height * 0.36, 260)
            VStack(spacing: Spacing.xxl) {
                Spacer(minLength: 0)
                switch state {
                case .loading:
                    PhaseRing(phase: .prepare, progress: 0) {
                        Text(verbatim: "0:00")
                            .font(.hub.runnerClock(ringDiameter: diameter))
                            .foregroundStyle(Color.hub.runnerText.opacity(0.25))
                            .redacted(reason: .placeholder)
                    }
                    .frame(width: diameter, height: diameter)
                    .shimmering()
                    .accessibilityLabel(CommonCopy.preparing)
                case .failed(let error):
                    message(ErrorCopy.message(for: error.runnerErrorCase), symbol: ErrorCopy.symbol(for: error.runnerErrorCase), retryable: ErrorCopy.isRetryable(error.runnerErrorCase))
                case .noProgramme:
                    message(RunnerCopy.string("runner.empty.no-programme"), symbol: "figure.strengthtraining.traditional", retryable: false)
                case .missingSession:
                    message(RunnerCopy.string("runner.empty.missing-session"), symbol: "questionmark.folder", retryable: false)
                case .nothingToRate:
                    message(RunnerCopy.string("runner.empty.nothing-to-rate"), symbol: "checkmark.circle", retryable: false)
                }
                Spacer(minLength: 0)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background { RunnerBackground(kind: .prepare) }
        .foregroundStyle(Color.hub.runnerText)
        #if os(iOS)
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(action: close) { Label(CommonCopy.close, systemImage: "xmark") }
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    private func message(_ text: String, symbol: String, retryable: Bool) -> some View {
        EmptyState(
            text, symbol: symbol, placement: .center,
            actionTitle: retryable ? CommonCopy.retry : nil, actionSymbol: "arrow.clockwise",
            action: retryable ? retry : nil)
    }
}

extension APIError {
    /// The French copy's case for an error of the runner or the Bilan.
    var runnerErrorCase: ErrorCase {
        switch self {
        case .unauthorized, .notPaired: .unauthorized
        case .notFound: .notFound
        case .tooLarge: .tooLarge
        case .invalid(let field, let detail): .invalid(field: field, detail: detail)
        case .rateLimited: .rateLimited
        case .upstream: .upstream(dataFrom: nil)
        case .offline: .offline
        case .timedOut, .server, .disabled: .server(lastSync: nil)
        default: .unknown
        }
    }
}
