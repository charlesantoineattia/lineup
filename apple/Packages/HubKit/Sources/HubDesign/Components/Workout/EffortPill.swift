import SwiftUI

/// One round's effort, shared by the log form (A13), the history card and the Bilan (A14):
/// "T1 7" in `effort(n)`, a `pencil` when the round only has a note, a dashed outline when it
/// is not rated yet. VoiceOver: "Tour 1, effort 7".
public struct EffortPill: View {
    let round: Int
    let rpe: Int?
    let hasNote: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    public init(round: Int, rpe: Int?, hasNote: Bool = false) {
        self.round = round
        self.rpe = rpe
        self.hasNote = hasNote
    }

    public var body: some View {
        HStack(spacing: Spacing.xs) {
            Text(WorkoutCopy.roundShort(round))
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
            if let rpe {
                Text(String(rpe))
                    .font(.system(.subheadline, design: .rounded, weight: .bold).monospacedDigit())
                    .foregroundStyle(Color.hub.onEffort(rpe))
                    .frame(minWidth: 18)
                    .padding(.horizontal, Spacing.xs)
                    .background(Color.hub.effort(rpe), in: .capsule)
                if hasNote {
                    Image(systemName: "text.bubble")
                        .imageScale(.small)
                        .foregroundStyle(.secondary)
                }
            } else if hasNote {
                Image(systemName: "pencil")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else {
                Text(verbatim: "–")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.leading, Spacing.s)
        .padding(.trailing, rpe == nil ? Spacing.s : Spacing.xxs)
        .padding(.vertical, Spacing.xxs)
        .frame(minHeight: 28)
        .background(fill, in: .capsule)
        .overlay {
            Capsule().strokeBorder(stroke, style: StrokeStyle(lineWidth: 1, dash: rpe == nil && !hasNote ? [3, 3] : []))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WorkoutCopy.pillLabel(round: round, rpe: rpe, hasNote: hasNote))
    }

    private var fill: Color {
        guard contrast != .increased else { return .clear }
        return rpe.map { Color.hub.effort($0).opacity(0.14) } ?? .clear
    }

    private var stroke: Color {
        if let rpe { return Color.hub.effort(rpe).opacity(contrast == .increased ? 1 : 0.5) }
        return Color.secondary.opacity(contrast == .increased ? 1 : 0.6)
    }
}
