import SwiftUI

extension HubColors {
    /// Text on an `effort(n)` fill: black or white, whichever reads better on that hue in each
    /// appearance, so the number stays at 4.5:1 from green to red.
    public func onEffort(_ value: Int) -> Color {
        let palette = EffortPalette(value: value)
        return Color.dynamic(
            light: Self.ink(on: palette, lightness: 0.40),
            dark: Self.ink(on: palette, lightness: 0.52),
            highContrastLight: Self.ink(on: palette, lightness: 0.32),
            highContrastDark: Self.ink(on: palette, lightness: 0.60)
        )
    }

    static func ink(on palette: EffortPalette, lightness: Double) -> PlatformColor {
        PlatformColor(white: inkWhite(on: palette, lightness: lightness), alpha: 1)
    }

    /// The grey level of the ink: black or white. Pure black, since a mid green such as
    /// `effort(1)` in high contrast falls under 4.5:1 with a softer near black.
    static func inkWhite(on palette: EffortPalette, lightness: Double) -> Double {
        let luminance = EffortPalette.luminance(palette.rgb(lightness: lightness))
        let onBlack = (luminance + 0.05) / 0.05
        let onWhite = 1.05 / (luminance + 0.05)
        return onBlack >= onWhite ? 0 : 1
    }
}

extension EffortPalette {
    /// WCAG relative luminance of an sRGB colour.
    static func luminance(_ rgb: (red: Double, green: Double, blue: Double)) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(rgb.red) + 0.7152 * linear(rgb.green) + 0.0722 * linear(rgb.blue)
    }
}
