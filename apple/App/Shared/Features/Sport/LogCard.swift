import HubCore
import HubDesign
import SwiftUI

/// One logged session (DESIGN §7.5): what was done, how it felt, round by round. A card, not a
/// row: logs are objects. Tapping it opens the log form.
struct LogCard: View {
    let log: WorkoutLog
    var isQueued = false
    /// The programme title is left out where the screen already names the programme.
    var showsProgramme = true

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            header
            if !log.circuits.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: Spacing.m) {
                    ForEach(Array(log.loggedCircuits.enumerated()), id: \.offset) { _, circuit in
                        LogCardCircuit(circuit: circuit)
                    }
                }
            }
            if !log.notes.isEmpty {
                Text(log.notes)
                    .font(.hub.body)
                    .foregroundStyle(.secondary)
                    .padding(.leading, Spacing.m)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color.hub.domainSport.secondary).frame(width: Spacing.xs)
                    }
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .hubCard()
        .contentShape(.rect(cornerRadius: Radius.card))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                if showsProgramme, !log.guideTitle.isEmpty {
                    Text(log.guideTitle)
                        .font(.hub.kicker)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(headline)
                    .font(.system(.headline, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
            }
            FlowLayout(spacing: Spacing.xs, lineSpacing: Spacing.xs) {
                if let seconds = log.seconds {
                    Chip(Formatters.duration(max(60, (seconds + 30) / 60 * 60)), symbol: "timer")
                }
                if let feeling = Feeling(logValue: log.feeling) {
                    Chip(feeling.label, symbol: Self.symbol(for: feeling), tone: .domain(.hub.domainSport))
                }
                if log.source == .later || log.source == .chat {
                    Chip(SportCopy.source(log.source), symbol: log.source == .chat ? "sparkles" : "clock.arrow.circlepath")
                }
                if !log.completed, !log.circuits.isEmpty {
                    Chip(SportCopy.string("sport.log.short"), symbol: "flag.checkered")
                }
                if isQueued {
                    Chip(CommonCopy.pendingSend, symbol: "arrow.triangle.2.circlepath", tone: .status(.waiting))
                }
            }
        }
    }

    /// "mar. 24 · 18 h 30 · Séance A".
    private var headline: String {
        var parts = [Formatters.shortDay(log.day)]
        if let time = log.localTimeValue { parts.append(Formatters.time(time)) }
        if !log.session.isEmpty { parts.append(log.session) }
        return parts.joined(separator: " · ")
    }

    static func symbol(for feeling: Feeling) -> String {
        switch feeling {
        case .veryHard: "flame.fill"
        case .hard: "flame"
        case .okay: "equal.circle"
        case .good: "hand.thumbsup"
        case .easy: "leaf"
        }
    }
}

private struct LogCardCircuit: View {
    let circuit: LoggedCircuit

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Text(circuit.name.isEmpty ? SportCopy.string("sport.circuit.untitled") : circuit.name)
                    .font(.hub.rowContext.weight(.semibold))
                Spacer(minLength: Spacing.s)
                Text(SportCopy.roundsFraction(circuit))
                    .font(.hub.number(.subheadline, weight: .medium))
                    .foregroundStyle(circuit.isShort ? AnyShapeStyle(Color.hub.statusPendingText) : AnyShapeStyle(.secondary))
            }
            ForEach(Array(circuit.exercises.enumerated()), id: \.offset) { _, exercise in
                LogCardExercise(exercise: exercise)
            }
        }
    }
}

private struct LogCardExercise: View {
    let exercise: LoggedExercise
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Spacing.s) {
                    title
                    Spacer(minLength: Spacing.s)
                    pills
                }
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    title
                    pills
                }
            }
            ForEach(exercise.efforts.filter { !$0.note.isEmpty }, id: \.round) { effort in
                Text(SportCopy.string("sport.log.round-note \(effort.round) \(effort.note)"))
                    .font(.hub.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
            Text(exercise.name)
                .font(.hub.rowContext)
                .foregroundStyle(exercise.done ? .primary : .secondary)
            if !amount.isEmpty {
                Text(amount)
                    .font(.hub.rowContext.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .strikethrough(!exercise.done, color: .secondary)
        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        .accessibilityLabel(exercise.done ? "\(exercise.name), \(amount)" : SportCopy.string("sport.log.not-done \(exercise.name)"))
    }

    /// "12 · 16 kg".
    private var amount: String {
        [exercise.reps, exercise.load].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder private var pills: some View {
        if !exercise.efforts.isEmpty {
            HStack(spacing: Spacing.xs) {
                ForEach(exercise.efforts, id: \.round) { effort in
                    EffortPill(round: effort.round, rpe: effort.rpe, hasNote: !effort.note.isEmpty)
                        .accessibilityLabel(SportEffortWords.pill(effort))
                }
            }
            .fixedSize()
        }
    }
}

/// VoiceOver words of an effort pill: "Tour 1, effort 7".
enum SportEffortWords {
    static func pill(_ effort: Effort) -> String {
        if let rpe = effort.rpe { return SportCopy.string("sport.effort.pill \(effort.round) \(rpe)") }
        if !effort.note.isEmpty { return SportCopy.string("sport.effort.pill.note \(effort.round)") }
        return SportCopy.string("sport.effort.pill.unrated \(effort.round)")
    }
}
