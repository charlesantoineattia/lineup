import SwiftUI

/// The type roles of DESIGN §12.2. System text styles only, so Dynamic Type applies everywhere;
/// the Mac gets its own point sizes from the same styles.
public struct HubFonts: Sendable {
    public func todaySentence(rounded: Bool) -> Font {
        .system(.largeTitle, design: rounded ? .rounded : .default, weight: .bold)
    }

    public func rootTitle(rounded: Bool) -> Font {
        .system(.largeTitle, design: rounded ? .rounded : .default, weight: .bold)
    }

    public var stateSentence: Font { .system(.title2, weight: .semibold) }
    public var stepText: Font { .system(.title2) }
    public var sectionTitle: Font { .system(.title3, weight: .semibold) }
    public var cardTitle: Font { .system(.headline) }
    public var rowTitle: Font { .system(.body) }
    public var rowTitleUnread: Font { .system(.body, weight: .semibold) }
    public var body: Font { .system(.body) }
    public var rowContext: Font { .system(.subheadline) }
    public var chip: Font { .system(.footnote) }
    public var footnote: Font { .system(.footnote) }
    public var kicker: Font { .system(.footnote, weight: .semibold) }
    public var sectionHeader: Font { .system(.footnote, weight: .semibold) }
    public var meta: Font { .system(.caption).monospacedDigit() }

    /// Refs: repo, `#412`, branch, command, check and tool names.
    public func ref(_ style: Font.TextStyle = .body, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .monospaced, weight: weight)
    }

    /// Gauge values, counts and the effort number.
    public var value: Font { .system(.title2, design: .rounded, weight: .semibold).monospacedDigit() }

    /// A rounded number at any text style, for counts inside rows and chips.
    public func number(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .rounded, weight: weight).monospacedDigit()
    }

    /// The runner clock and reps number scale with the ring, not with Dynamic Type (DESIGN §12.2).
    public func runnerClock(ringDiameter: CGFloat, reps: Bool = false) -> Font {
        .system(size: ringDiameter * 0.28, weight: reps ? .semibold : .light, design: .rounded).monospacedDigit()
    }
}

extension Font {
    public static var hub: HubFonts { HubFonts() }
}

/// The colour of list section headers and of the counts beside them. A list header already
/// draws its text in the secondary style, and `.secondary` inside it dims once more (about
/// 1.7:1); this fixed opacity of the primary colour keeps 4.5:1 on the grouped backgrounds of
/// both appearances (`TokenTests`).
public enum SectionHeaderColor {
    public static let opacity = 0.62
    public static var color: Color { Color.primary.opacity(opacity) }
}

extension View {
    /// List section headers: footnote semibold, uppercase with 0.5 pt tracking, in
    /// `SectionHeaderColor`.
    public func hubSectionHeaderStyle() -> some View {
        font(.hub.sectionHeader)
            .textCase(.uppercase)
            .tracking(0.5)
            .foregroundStyle(SectionHeaderColor.color)
    }

    /// The date kicker of Aujourd'hui: footnote semibold, secondary, never uppercase.
    public func hubKickerStyle() -> some View {
        font(.hub.kicker)
            .textCase(nil)
            .foregroundStyle(.secondary)
    }
}
