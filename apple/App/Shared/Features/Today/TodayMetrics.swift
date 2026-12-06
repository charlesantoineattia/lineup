import HubDesign
import SwiftUI

/// The sizes, tints and fonts of Aujourd'hui, built from the `HubDesign` tokens. The few values
/// `HubDesign` has no token for yet are named here once and listed in the A8 report: a tinted
/// disc's fill, a symbol badge's fill, the mini ring's stroke, the hero badge, the mini gauge's
/// width.
enum TodayMetrics {
    /// A symbol column as wide as `ItemRow`'s, so every glyph of the list lines up.
    static let symbolSlot = HubSize.statusGlyph + Spacing.xs

    /// The fill behind a tinted control (the meal row's camera disc).
    static let tintFill = 0.12
    /// The fill behind a domain symbol (live rows, the hero's badge).
    static let symbolFill = 0.14
    /// The stroke of the small timer ring of a live row and of the hero.
    static let miniRingStroke: CGFloat = 3
    /// The hero card's symbol badge.
    static let heroBadge = HubSize.touchTarget - Spacing.xs
    /// One mini gauge of the meal line.
    static let miniGaugeWidth: CGFloat = 120

    static var glyphFont: Font { .hub.rowTitle.weight(.medium) }
    static var linkFont: Font { .hub.rowContext.weight(.semibold) }

    #if os(macOS)
    static let rowHeight = HubSize.macRowComfortable
    static let compactRowHeight = HubSize.macRowCompact
    static let rowVertical = Spacing.rowVerticalCompact
    static let cameraButton = HubSize.macRowCompact
    static let liveBadge = HubSize.macRowComfortable
    static let runningRowContent = HubSize.macRowCompact
    #else
    static let runningRowContent = HubSize.statusGlyph
    static let rowHeight = HubSize.iPhoneRowMinimum
    static let compactRowHeight = HubSize.touchTarget
    static let rowVertical = Spacing.rowVerticalRegular
    static let cameraButton = HubSize.touchTarget
    static let liveBadge = HubSize.touchTarget
    #endif
}
