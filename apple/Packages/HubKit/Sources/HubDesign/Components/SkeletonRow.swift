import SwiftUI

/// A redacted placeholder in the shape of an `ItemRow`, for a first load without cache
/// (DESIGN §10). 3 to 6 per section, a slow shimmer, none under Reduce Motion. Never a spinner.
public struct SkeletonRow: View {
    let seed: Int
    let density: RowDensity

    public init(seed: Int = 0, density: RowDensity = .regular) {
        self.seed = seed
        self.density = density
    }

    /// Title and context widths vary by seed so a column of skeletons reads like real rows.
    private var widths: (title: CGFloat, context: CGFloat) {
        let titles: [CGFloat] = [0.78, 0.62, 0.9, 0.7, 0.55, 0.84]
        let contexts: [CGFloat] = [0.5, 0.68, 0.42, 0.58, 0.64, 0.38]
        return (titles[seed % titles.count], contexts[(seed * 5 + 1) % contexts.count])
    }

    public var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            Circle()
                .fill(.fill.secondary)
                .frame(width: HubSize.statusGlyph, height: HubSize.statusGlyph)
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack(spacing: Spacing.m) {
                    bar(height: 13, fraction: widths.title)
                    bar(height: 9, fraction: 0.12).frame(maxWidth: 36)
                }
                bar(height: 10, fraction: widths.context)
            }
            .padding(.top, 3)
        }
        .padding(.vertical, density == .compact ? Spacing.rowVerticalCompact : Spacing.rowVerticalRegular)
        .frame(minHeight: density == .compact ? HubSize.macRowComfortable : 52, alignment: .center)
        .shimmering()
        .accessibilityElement()
        .accessibilityLabel(CommonCopy.string("common.loading"))
    }

    private func bar(height: CGFloat, fraction: CGFloat) -> some View {
        GeometryReader { proxy in
            Capsule()
                .fill(.fill.secondary)
                .frame(width: proxy.size.width * fraction, height: height)
        }
        .frame(height: height)
    }
}

extension View {
    /// A slow highlight sweeping across placeholders. Stops under Reduce Motion.
    public func shimmering(active: Bool = true) -> some View {
        modifier(Shimmer(active: active))
    }
}

struct Shimmer: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if active && !reduceMotion {
            content.overlay {
                TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                    let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                    GeometryReader { proxy in
                        LinearGradient(
                            colors: [.clear, highlight, .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: proxy.size.width * 0.6)
                        .offset(x: (proxy.size.width * 1.6) * phase - proxy.size.width * 0.6)
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
            }
        } else {
            content
        }
    }

    private var highlight: Color {
        colorScheme == .dark ? .white.opacity(0.10) : .white.opacity(0.55)
    }
}
