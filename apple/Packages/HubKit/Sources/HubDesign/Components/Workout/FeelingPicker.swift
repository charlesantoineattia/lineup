import HubCore
import SwiftUI

/// "Ressenti global": five segments "Très dur | Dur | Correct | Bien | Facile" (DESIGN §7.4),
/// shared by the Bilan (A14) and the log form (A13). A second tap on the chosen one clears it.
/// At the accessibility text sizes, or when the five words do not fit, it becomes a vertical
/// list of five rows (DESIGN §14).
public struct FeelingPicker: View {
    @Binding var selection: Feeling?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace

    public init(selection: Binding<Feeling?>) {
        _selection = selection
    }

    public var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                list
            } else {
                ViewThatFits(in: .horizontal) {
                    segments
                    list
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WorkoutCopy.feelingLabel)
    }

    private var segments: some View {
        HStack(spacing: Spacing.xxs) {
            ForEach(Feeling.allCases, id: \.self) { feeling in
                Button {
                    choose(feeling)
                } label: {
                    Text(feeling.label)
                        .font(.subheadline.weight(selection == feeling ? .semibold : .regular))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(selection == feeling ? AnyShapeStyle(Color.hub.onTint) : AnyShapeStyle(.primary))
                        .padding(.horizontal, Spacing.s)
                        .frame(maxWidth: .infinity, minHeight: HubSize.touchTarget)
                        .background {
                            if selection == feeling {
                                Capsule()
                                    .fill(Color.hub.tint)
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == feeling ? .isSelected : [])
            }
        }
        .padding(Spacing.xxs)
        .background(contrast == .increased ? AnyShapeStyle(.clear) : AnyShapeStyle(.fill.tertiary), in: .capsule)
        .overlay {
            if contrast == .increased { Capsule().strokeBorder(.secondary, lineWidth: 1) }
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(Feeling.allCases, id: \.self) { feeling in
                Button {
                    choose(feeling)
                } label: {
                    HStack {
                        Text(feeling.label)
                            .font(.body)
                            .foregroundStyle(.primary)
                        Spacer(minLength: Spacing.s)
                        if selection == feeling {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.hub.tint)
                        }
                    }
                    .padding(.horizontal, Spacing.l)
                    .frame(minHeight: HubSize.touchTarget)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == feeling ? .isSelected : [])
                if feeling != Feeling.allCases.last {
                    Divider().padding(.leading, Spacing.l)
                }
            }
        }
        .background(.fill.quaternary, in: .rect(cornerRadius: Radius.control, style: .continuous))
    }

    private func choose(_ feeling: Feeling) {
        let animation = reduceMotion ? HubMotion.reducedFade : HubMotion.spring
        withAnimation(animation) {
            selection = Feeling.choice(after: feeling, current: selection)
        }
    }
}
