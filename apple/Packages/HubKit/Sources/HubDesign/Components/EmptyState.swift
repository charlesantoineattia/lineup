import SwiftUI

/// One sentence, secondary, top-aligned, at most one action, no illustration (DESIGN §10).
/// A detail pane with nothing selected centres it instead.
public struct EmptyState: View {
    public enum Placement: Sendable {
        case top
        case center
    }

    let message: String
    let detail: String?
    let symbol: String?
    let actionTitle: String?
    let actionSymbol: String?
    let action: (@MainActor () -> Void)?
    let placement: Placement

    public init(
        _ message: String,
        detail: String? = nil,
        symbol: String? = nil,
        placement: Placement = .top,
        actionTitle: String? = nil,
        actionSymbol: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        self.message = message
        self.detail = detail
        self.symbol = symbol
        self.placement = placement
        self.actionTitle = actionTitle
        self.actionSymbol = actionSymbol
        self.action = action
    }

    public var body: some View {
        VStack(alignment: placement == .center ? .center : .leading, spacing: Spacing.s) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.title3)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, Spacing.xxs)
                    .accessibilityHidden(true)
            }
            Text(message)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Label {
                        Text(actionTitle)
                    } icon: {
                        if let actionSymbol { Image(systemName: actionSymbol) }
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(Color.hub.tint)
                .padding(.top, Spacing.s)
            }
        }
        .multilineTextAlignment(placement == .center ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: placement == .center ? 420 : .infinity, alignment: placement == .center ? .center : .leading)
        .padding(.horizontal, Spacing.screenMargin)
        .padding(.vertical, Spacing.xxl)
        .frame(
            maxWidth: .infinity,
            maxHeight: placement == .center ? .infinity : nil,
            alignment: placement == .center ? .center : .topLeading
        )
        .accessibilityElement(children: .contain)
    }
}

extension EmptyState {
    /// "Hors ligne, et rien en mémoire pour l'instant." with "Réessayer".
    public static func offline(retry: @escaping @MainActor () -> Void) -> EmptyState {
        EmptyState(
            CommonCopy.string("state.offline_empty"),
            symbol: "wifi.slash",
            actionTitle: CommonCopy.retry,
            actionSymbol: "arrow.clockwise",
            action: retry
        )
    }

    /// The detail pane of `AdaptivePanes` with nothing selected.
    public static var nothingSelected: EmptyState {
        EmptyState(CommonCopy.nothingSelected, placement: .center)
    }
}
