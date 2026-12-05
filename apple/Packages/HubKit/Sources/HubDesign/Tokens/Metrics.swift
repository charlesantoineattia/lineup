import SwiftUI

/// The spacing scale of DESIGN §12.3, in points.
public enum Spacing {
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 20
    public static let xxl: CGFloat = 24
    public static let xxxl: CGFloat = 32
    public static let jumbo: CGFloat = 48

    public static let scale: [CGFloat] = [xxs, xs, s, m, l, xl, xxl, xxxl, jumbo]

    public static let screenMargin: CGFloat = l
    public static let macDetailMargin: CGFloat = xl
    public static let cardPadding: CGFloat = l
    public static let section: CGFloat = xxl
    public static let rowVerticalRegular: CGFloat = 10
    public static let rowVerticalCompact: CGFloat = 6
}

/// Continuous corner radii of DESIGN §12.3.
public enum Radius {
    /// Thumbnails, code blocks.
    public static let thumbnail: CGFloat = 8
    /// Controls, fields, small cards.
    public static let control: CGFloat = 12
    /// Cards, prompt blocks, images.
    public static let card: CGFloat = 16
    /// Hero cards: totals, `PersoHero`, the runner exercise block.
    public static let hero: CGFloat = 22

    /// A shape nested inside a padded container keeps concentric corners.
    public static func nested(in outer: CGFloat, padding: CGFloat) -> CGFloat {
        max(outer - padding, 0)
    }
}

/// Fixed sizes of DESIGN §12.3.
public enum HubSize {
    public static let touchTarget: CGFloat = 44
    public static let macRowCompact: CGFloat = 28
    public static let macRowComfortable: CGFloat = 36
    public static let iPhoneRowMinimum: CGFloat = 60
    public static let runnerControl: CGFloat = 60
    public static let runnerMainControl: CGFloat = 84
    public static let stepperButton: CGFloat = 60
    public static let effortTrack: CGFloat = 56
    public static let thumbnail: CGFloat = 56
    public static let statusGlyph: CGFloat = 20
    public static let dot: CGFloat = 6
    public static let ringStroke: CGFloat = 9
    public static let readingWidth: CGFloat = 680
    public static let paletteWidth: CGFloat = 640
    public static let washHeight: CGFloat = 220
    public static let sidebarWidth: CGFloat = 220
}

extension RoundedRectangle {
    public static func hub(_ radius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }
}

extension View {
    /// The one soft shadow for floating elements: toast, effort bar, palette.
    public func hubFloatingShadow() -> some View {
        shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 4)
    }

    /// Grows a button's label to the 44 × 44 pt hit area of DESIGN §12.3 on iOS (the Mac keeps
    /// its pointer-sized controls). Apply it inside the label, so the hit area grows with it.
    public func hubTouchTarget(width: Bool = true) -> some View {
        #if os(iOS)
        frame(minWidth: width ? HubSize.touchTarget : nil, minHeight: HubSize.touchTarget)
            .contentShape(.rect)
        #else
        contentShape(.rect)
        #endif
    }

    /// The ring's glow, the only decorative light of the app.
    public func hubGlow(_ color: Color) -> some View {
        shadow(color: color.opacity(0.35), radius: 9)
    }

    /// Caps reading text at 680 pt and centres it on wide containers.
    public func hubReadingWidth() -> some View {
        frame(maxWidth: HubSize.readingWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    /// A card that separates by background level, never by a shadow (DESIGN §12.3).
    public func hubCard(radius: CGFloat = Radius.card, padding: CGFloat = Spacing.cardPadding) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.hubSecondaryGroupedBackground, in: .rect(cornerRadius: radius, style: .continuous))
    }
}

extension Color {
    /// `secondarySystemGroupedBackground`, the card level on top of a grouped background.
    public static var hubSecondaryGroupedBackground: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        // On the Mac the window background is near white: a card reads as a light fill on it.
        Color(nsColor: .quaternarySystemFill)
        #endif
    }

    /// `systemGroupedBackground`, the screen level of inset grouped lists.
    public static var hubGroupedBackground: Color {
        #if os(iOS)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    /// `systemBackground`.
    public static var hubBackground: Color {
        #if os(iOS)
        Color(uiColor: .systemBackground)
        #else
        Color(nsColor: .textBackgroundColor)
        #endif
    }
}
