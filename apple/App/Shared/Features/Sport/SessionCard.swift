import HubCore
import HubDesign
import SwiftUI

/// One session of a programme (DESIGN §7.2): how long it takes, its circuits and numbered
/// exercises, and "Commencer la séance".
struct SessionCard: View {
    let session: SessionPlan
    var isRunning = false
    let open: (ExerciseRef) -> Void
    let start: () -> Void
    /// "Une séance est en cours", asked from this card's button when another run is saved.
    var asksToRestart: Binding<Bool> = .constant(false)
    var resume: () -> Void = {}
    var restart: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    Text(session.name)
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: Spacing.s)
                    if isRunning {
                        Chip(SportCopy.string("sport.programme.running"), symbol: "figure.run", tone: .status(.running))
                    }
                }
                FlowLayout(spacing: Spacing.xs, lineSpacing: Spacing.xs) {
                    Chip(session.estimateLabel, symbol: "timer")
                    Chip(SportCopy.exercises(session.exerciseCount), symbol: "list.number")
                }
                if !session.notes.isEmpty {
                    Text(session.notes)
                        .font(.hub.rowContext)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            ForEach(Array(session.circuits.enumerated()), id: \.offset) { c, circuit in
                CircuitBlock(circuit: circuit, number: numberBefore(c)) { e in
                    open(ExerciseRef(circuit: c, exercise: e))
                }
            }

            Button(action: start) {
                Label(SportCopy.string(isRunning ? "sport.programme.resume.short" : "sport.programme.start"), systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.xs)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: Radius.control))
            .controlSize(.large)
            .tint(Color.hub.tint)
            .accessibilityLabel(SportCopy.string(isRunning ? "sport.programme.resume.named \(session.name)" : "sport.programme.start.named \(session.name)"))
            .confirmationDialog(SportCopy.string("sport.programme.running.title"), isPresented: asksToRestart, titleVisibility: .visible) {
                Button(SportCopy.string("sport.programme.running.resume"), action: resume)
                Button(SportCopy.string("sport.programme.running.restart"), role: .destructive, action: restart)
                Button(CommonCopy.cancel, role: .cancel) {}
            }
        }
        .hubCard(radius: Radius.hero, padding: Spacing.cardPadding + Spacing.xxs)
    }

    /// Exercises are numbered across the whole session.
    private func numberBefore(_ circuit: Int) -> Int {
        session.circuits.prefix(circuit).reduce(0) { $0 + $1.exercises.count }
    }
}

private struct CircuitBlock: View {
    let circuit: CircuitPlan
    let number: Int
    let open: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                let header = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
                header {
                    Text(circuit.name.isEmpty ? SportCopy.string("sport.circuit.untitled") : circuit.name)
                        .font(.hub.cardTitle)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.s) }
                    Text(SportCopy.string("sport.circuit.rounds \(circuit.rounds)"))
                        .font(.hub.number(.subheadline))
                        .foregroundStyle(.secondary)
                }
                if let rest {
                    Label {
                        Text(rest)
                    } icon: {
                        Image(systemName: "pause.circle")
                    }
                    .labelStyle(SportCompactLabelStyle())
                    .font(.hub.footnote)
                    .foregroundStyle(.secondary)
                }
                if !circuit.notes.isEmpty {
                    Text(circuit.notes)
                        .font(.hub.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(circuit.exercises.enumerated()), id: \.offset) { e, exercise in
                    if e > 0 {
                        Divider().padding(.leading, HubSize.thumbnail + Spacing.m)
                    }
                    Button { open(e) } label: {
                        ExerciseRow(exercise: exercise, number: number + e + 1)
                    }
                    .buttonStyle(SportRowButtonStyle())
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// "repos 20 s entre exercices · 1 min 30 entre tours".
    private var rest: String? {
        let between = circuit.restBetweenExercises
        let rounds = circuit.rounds > 1 ? circuit.restBetweenRounds : 0
        switch (between > 0, rounds > 0) {
        case (true, true):
            return SportCopy.string("sport.rest.exercises \(Formatters.duration(between))") + " · "
                + SportCopy.string("sport.rest.rounds \(Formatters.duration(rounds))")
        case (true, false): return SportCopy.string("sport.rest.exercises \(Formatters.duration(between))")
        case (false, true): return SportCopy.string("sport.rest.rounds.alone \(Formatters.duration(rounds))")
        case (false, false): return nil
        }
    }
}

/// One exercise of a circuit: thumbnail or number, name, amount, load, the first line of its cue.
struct ExerciseRow: View {
    let exercise: ExercisePlan
    let number: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
        layout {
            ExerciseThumbnail(exercise: exercise, number: number)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(exercise.name)
                    .font(.hub.rowTitle.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if !exercise.load.isEmpty {
                    // The load goes under the amount rather than cutting it short.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Spacing.s) { amount; load }
                        VStack(alignment: .leading, spacing: Spacing.xs) { amount; load }
                    }
                } else {
                    amount
                }
                if let cue {
                    Text(cue)
                        .font(.hub.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize {
                Image(systemName: "info.circle")
                    .font(.body)
                    .foregroundStyle(Color.hub.tint)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Spacing.s)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint(SportCopy.string("sport.exercise.open.hint"))
    }

    @ViewBuilder private var amount: some View {
        if !exercise.amount.isEmpty {
            Text(exercise.amount)
                .font(.hub.rowContext.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private var load: some View {
        Chip(exercise.load, symbol: "scalemass", size: .small)
            .fixedSize()
    }

    private var cue: String? {
        exercise.instructions.split(whereSeparator: \.isNewline).first.map(String.init)
    }

    private var accessibilityText: String {
        [SportCopy.string("sport.exercise.number \(number)"), exercise.name, exercise.amount, exercise.load, cue ?? ""]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// The 56 pt picture of an exercise, or its number on the domain tint when it has none.
struct ExerciseThumbnail: View {
    let exercise: ExercisePlan
    let number: Int
    var size: CGFloat = HubSize.thumbnail

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let image = exercise.imageName {
                HubImage(image, cornerRadius: Radius.thumbnail, maxPixelSize: size * 3)
                    .frame(width: size, height: size)
                Text(String(number))
                    .font(.system(.caption2, design: .rounded, weight: .bold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .padding(.horizontal, Spacing.xs)
                    .padding(.vertical, Spacing.xxs)
                    .background(.regularMaterial, in: .capsule)
                    .padding(Spacing.xs)
            } else {
                Text(String(number))
                    .font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .frame(width: size, height: size)
                    .background(Color.hub.domainSport.quaternary, in: .rect(cornerRadius: Radius.thumbnail, style: .continuous))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A row inside a card: a soft highlight while pressed, no tint on the label.
struct SportRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle.hub(Radius.control)
                    .fill(.fill.tertiary)
                    .padding(.horizontal, -Spacing.s)
                    .opacity(configuration.isPressed ? 1 : 0)
            }
    }
}
