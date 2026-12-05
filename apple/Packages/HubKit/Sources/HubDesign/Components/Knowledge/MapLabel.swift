import HubCore
import SwiftUI

/// A label over the map (DESIGN §7.12.5): a fiche title on a material capsule, 6 pt right of its
/// node, or a group name with its count. Solid under Reduce Transparency.
public struct MapLabel: View {
    public enum Style: Sendable {
        case fiche(selected: Bool)
        case group(count: Int)
    }

    let text: String
    let style: Style
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    public init(_ text: String, style: Style) {
        self.text = text
        self.style = style
    }

    public var body: some View {
        switch style {
        case .fiche(let selected):
            Text(text)
                .font(selected ? .caption.weight(.semibold) : .caption)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .padding(.vertical, MapMetrics.labelVerticalPadding)
                .padding(.horizontal, MapMetrics.labelHorizontalPadding)
                .background(capsuleFill, in: .capsule)
                .overlay {
                    if selected || contrast == .increased {
                        Capsule().strokeBorder(selected ? Color.hub.tint : Color.secondary.opacity(0.5), lineWidth: 1)
                    }
                }
                .fixedSize()
        case .group(let count):
            HStack(spacing: Spacing.xs) {
                Text(text)
                Text(count, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.vertical, MapMetrics.labelVerticalPadding)
            .padding(.horizontal, MapMetrics.labelHorizontalPadding)
            .background(groupFill, in: .capsule)
            .fixedSize()
        }
    }

    /// Close to solid, so the secondary text never takes the colours of the nodes behind.
    private var groupFill: AnyShapeStyle {
        AnyShapeStyle(Color.hub.mapBackground.opacity(reduceTransparency ? 1 : 0.94))
    }

    private var capsuleFill: AnyShapeStyle {
        reduceTransparency ? AnyShapeStyle(Color.hubBackground) : AnyShapeStyle(.regularMaterial)
    }
}

/// The fixed sizes of the map (DESIGN §7.12.12).
public enum MapMetrics {
    public static let labelVerticalPadding: CGFloat = 4
    public static let labelHorizontalPadding: CGFloat = 8
    public static let selectionRing: CGFloat = 2
    public static let peekDetent: CGFloat = 132
    public static let inspectorWidth: CGFloat = 360
    public static let paneMinimum: CGFloat = 360
    #if os(macOS)
    public static let button: CGFloat = 28
    public static let listColumn: CGFloat = 320
    #else
    public static let button: CGFloat = 44
    public static let listColumn: CGFloat = 320
    #endif
    /// One-finger orbit starts this far from the leading edge, so the back swipe keeps working.
    public static let edgeSwipeGuard: CGFloat = 24
}
