import HubAPI
import HubCore
import HubDesign
import SwiftUI

/// What a Sport screen shows above its content when its source failed (DESIGN §10): the
/// offline banner with the age of the data kept, or the error with "Réessayer".
struct SportStatusBanner: View {
    let error: APIError?
    let dataFrom: Date?
    var offlineMessage: String?
    let retry: @MainActor () -> Void

    var body: some View {
        if let error {
            if error.isConnectivity {
                if let offlineMessage {
                    SourceBanner(offlineText(offlineMessage), symbol: "wifi.slash")
                } else if let dataFrom {
                    SourceBanner.offline(dataFrom: dataFrom)
                } else {
                    SourceBanner(CommonCopy.offlineShort, symbol: "wifi.slash")
                }
            } else {
                SourceBanner.error(SportErrors.errorCase(error, lastSync: dataFrom), now: HubClock.now, retry: retry)
            }
        }
    }

    private func offlineText(_ message: String) -> String {
        guard let dataFrom else { return message }
        return SportCopy.string("sport.offline.with-data \(message) \(RelativeAge().clock(dataFrom))")
    }
}

/// A source that failed with nothing kept to show: the error's sentence, and "Réessayer" when
/// it can be retried.
struct SportErrorState: View {
    let error: APIError
    let retry: @MainActor () -> Void

    var body: some View {
        let errorCase = SportErrors.errorCase(error)
        if ErrorCopy.isRetryable(errorCase) {
            EmptyState(
                SportCopy.message(for: error), symbol: ErrorCopy.symbol(for: errorCase),
                actionTitle: CommonCopy.retry, actionSymbol: "arrow.clockwise", action: retry)
        } else {
            EmptyState(SportCopy.message(for: error), symbol: ErrorCopy.symbol(for: errorCase))
        }
    }
}

/// A first load without cache: a few placeholder rows, never a spinner page.
struct SportSkeleton: View {
    var rows = 4

    var body: some View {
        ForEach(0..<rows, id: \.self) { index in
            SkeletonRow(seed: index)
        }
    }
}

/// The rounded tile of a domain symbol that leads Sport rows.
struct SportSymbolTile: View {
    let symbol: String
    var color: Color = .hub.domainSport
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = SportMetrics.symbolTile

    var body: some View {
        Image(systemName: symbol)
            .font(.callout.weight(.semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.quaternary, in: .rect(cornerRadius: Radius.thumbnail, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A list section header in the shared style: footnote semibold, uppercase, secondary.
struct SportSectionTitle: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).hubSectionHeaderStyle()
            Spacer(minLength: Spacing.s)
            if let trailing {
                Text(trailing).font(.hub.meta).foregroundStyle(.secondary)
            }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// The grouped screen background behind card feeds.
    func sportFeedBackground() -> some View {
        background(Color.hubGroupedBackground.ignoresSafeArea())
    }

    /// The margins of a card feed.
    func sportFeedMargins() -> some View {
        padding(.horizontal, SportFeed.margin)
            .padding(.top, Spacing.s)
            .padding(.bottom, Spacing.jumbo)
    }
}
