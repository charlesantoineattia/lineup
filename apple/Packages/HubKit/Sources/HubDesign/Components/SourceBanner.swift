import HubCore
import SwiftUI

/// The inline banner under the navigation bar: offline, stale, unpaired, source errors,
/// external content (DESIGN §3.2, §4.4, §9.2, §10). Calm and factual; one action at most.
public struct SourceBanner: View {
    public enum Tone: Sendable {
        /// Offline, external content: secondary.
        case neutral
        /// Stale data: amber.
        case caution
        /// Unpaired, a failing source: the attention colour on the symbol only.
        case critical
    }

    public struct Action {
        let title: String
        let symbol: String?
        let perform: @MainActor () -> Void

        public init(_ title: String, symbol: String? = nil, perform: @escaping @MainActor () -> Void) {
            self.title = title
            self.symbol = symbol
            self.perform = perform
        }
    }

    let message: String
    let symbol: String
    let tone: Tone
    let action: Action?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    /// Every symbol sits in the same slot, so the messages of stacked banners line up.
    @ScaledMetric(relativeTo: .subheadline) private var symbolSlot: CGFloat = 22

    public init(_ message: String, symbol: String, tone: Tone = .neutral, action: Action? = nil) {
        self.message = message
        self.symbol = symbol
        self.tone = tone
        self.action = action
    }

    public var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
        layout {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Image(systemName: symbol)
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(symbolColor)
                    .font(.subheadline.weight(.semibold))
                    .frame(width: symbolSlot)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(tone == .caution ? Color.hub.statusPendingText : .primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: HubSize.touchTarget, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let action {
                Button(action: action.perform) {
                    Text(action.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.hub.tint)
                        .padding(.horizontal, Spacing.xs)
                        .frame(minHeight: HubSize.touchTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, Spacing.xs)
        .padding(.horizontal, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background, in: .rect(cornerRadius: Radius.control, style: .continuous))
        .overlay {
            if contrast == .increased {
                RoundedRectangle.hub(Radius.control).strokeBorder(.separator, lineWidth: 1)
            }
        }
    }

    private var symbolColor: Color {
        switch tone {
        case .neutral: .secondary
        // Yellow on the amber wash is too faint for a symbol: the darker text tone keeps its shape.
        case .caution: .hub.statusPendingText
        case .critical: .hub.statusAttention
        }
    }

    private var background: AnyShapeStyle {
        switch tone {
        case .neutral, .critical: AnyShapeStyle(.fill.tertiary)
        case .caution: AnyShapeStyle(Color.hub.statusPending.opacity(Self.cautionFillOpacity))
        }
    }

    static let cautionFillOpacity = 0.14
}

extension SourceBanner {
    /// "Hors ligne · données de 14:32".
    public static func offline(dataFrom: Date, ages: RelativeAge = RelativeAge()) -> SourceBanner {
        SourceBanner(CommonCopy.string("banner.offline \(ages.clock(dataFrom))"), symbol: "wifi.slash")
    }

    /// "Cet appareil n'est plus appairé." with "Appairer à nouveau".
    public static func unpaired(pair: @escaping @MainActor () -> Void) -> SourceBanner {
        SourceBanner(
            CommonCopy.string("banner.unpaired"),
            symbol: "lock.slash.fill",
            tone: .critical,
            action: Action(CommonCopy.string("banner.unpaired.action"), perform: pair)
        )
    }

    /// The banner of a source past its threshold, or nil while it is fresh enough.
    public static func stale(_ freshness: Freshness, now: Date = HubClock.now, retry: (@MainActor () -> Void)? = nil) -> SourceBanner? {
        guard let text = freshness.bannerText(now: now) else { return nil }
        let action = retry.map { Action(CommonCopy.retry, perform: $0) }
        return SourceBanner(text, symbol: "exclamationmark.triangle.fill", tone: .caution, action: freshness.source == .work ? nil : action)
    }

    /// "Contenu externe : les liens sont désactivés."
    public static var externalContent: SourceBanner {
        SourceBanner(CommonCopy.string("banner.external"), symbol: "shield.lefthalf.filled")
    }

    /// An error of DESIGN §10, with "Réessayer" when it can be retried.
    public static func error(_ error: ErrorCase, now: Date = HubClock.now, retry: (@MainActor () -> Void)? = nil) -> SourceBanner {
        let action = ErrorCopy.isRetryable(error) ? retry.map { Action(CommonCopy.retry, perform: $0) } : nil
        return SourceBanner(
            ErrorCopy.message(for: error, now: now),
            symbol: ErrorCopy.symbol(for: error),
            tone: error == .offline ? .neutral : .critical,
            action: action
        )
    }
}
