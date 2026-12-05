import HubDesign
import SwiftUI

/// Cards in one or two equal columns, laid out eagerly: a lazy grid sized its cells before it
/// knew its width and kept them. The screen passes the width of its feed, measured on the
/// scroll view, so the grid never resizes itself from its own content. A lone card takes the
/// whole width; so does every card at accessibility sizes.
struct SportCardGrid<Item: Identifiable, Cell: View>: View {
    let items: [Item]
    /// The width the feed gives its content (`SportFeed.contentWidth`).
    let width: CGFloat
    var spacing: CGFloat = Spacing.m
    @ViewBuilder let cell: (Item) -> Cell
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = columns
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(stride(from: 0, to: items.count, by: count)), id: \.self) { start in
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(items[start..<min(start + count, items.count)]) { item in
                        cell(item).frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    if count > 1, items.count - start < count {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var columns: Int {
        items.count > 1 && width >= SportMetrics.twoColumns && !typeSize.isAccessibilitySize ? 2 : 1
    }
}

/// The margins and width of a card feed (Programme, Historique).
enum SportFeed {
    static var margin: CGFloat {
        #if os(macOS)
        Spacing.macDetailMargin
        #else
        Spacing.screenMargin
        #endif
    }

    /// The content's width in a scroll view `scrollWidth` wide.
    static func contentWidth(_ scrollWidth: CGFloat) -> CGFloat {
        min(scrollWidth, SportMetrics.feedMaxWidth) - margin * 2
    }
}
