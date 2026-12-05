import HubDesign
import SwiftUI

/// What a feature's root view shows until its item fills it: the screen's name and symbol and
/// "Bientôt." on the real navigation chrome, with the route underneath so a deep link can be
/// checked on a screenshot (ARCHITECTURE §4.1).
struct FeaturePlaceholder: View {
    let feature: Feature
    let route: Route
    @Environment(\.shellColumn) private var column
    @Environment(Router.self) private var router

    init(_ feature: Feature, route: Route) {
        self.feature = feature
        self.route = route
    }

    var body: some View {
        placeholder
            .toolbar {
                // A sheet or a cover the feature has not filled yet still closes.
                if column == .presented {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(CommonCopy.close, systemImage: "xmark") { router.dismiss(route) }
                    }
                }
            }
    }

    private var placeholder: some View {
        VStack(spacing: Spacing.l) {
            EmptyState(feature.title, detail: ShellCopy.soon, symbol: feature.symbol, placement: .center)
            Text(verbatim: String(describing: route))
                .font(.caption.monospaced())
                .foregroundStyle(.tertiary)
                .textSelection(.enabled)
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.bottom, Spacing.xxl)
        }
        .navigationTitle(feature.title)
    }
}
