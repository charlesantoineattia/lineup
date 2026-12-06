import SwiftUI

/// The label of a bottom action bar's primary button: its title beside its symbol while the bar
/// runs horizontally (the unfolded Duo, a plain iPhone, the Mac's toolbar), the symbol alone
/// once the system moves the bar into the folded Duo's vertical side strip (DESIGN §19.2,
/// §19.4). The title stays the accessibility label either way.
///
/// A toolbar ignores label styles on a `Label`, so this is a view of its own:
/// `Button(action: merge) { HubBarLabel("Fusionner", systemImage: "arrow.triangle.merge") }`.
public struct HubBarLabel: View {
    let title: String
    let systemImage: String

    public init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    public var body: some View {
        #if os(iOS)
        if #available(iOS 27.1, *) {
            ToolbarEdgeReader { edge in
                content(showsTitle: edge == nil)
            }
        } else {
            content(showsTitle: true)
        }
        #else
        content(showsTitle: true)
        #endif
    }

    @ViewBuilder
    private func content(showsTitle: Bool) -> some View {
        if showsTitle {
            HStack(spacing: Spacing.xs) {
                Image(systemName: systemImage)
                Text(title)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
        } else {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
        }
    }
}
