import AppKit
import SwiftUI
import Testing
import enum HubCore.HubLanguage
@testable import HubDesign

@Suite("Colour tokens")
struct TokenTests {
    @Test("Every token resolves in the package's asset catalog", arguments: HubColors.Token.allCases)
    func tokenResolves(_ token: HubColors.Token) {
        #expect(NSColor(named: token.rawValue, bundle: .hubDesign) != nil)
    }

    @Test("Tokens carry their light and dark values of DESIGN §12.1")
    func tintValues() throws {
        let tint = try #require(NSColor(named: "tint", bundle: .hubDesign))
        #expect(hex(tint, .aqua) == "5856D6")
        #expect(hex(tint, .darkAqua) == "7D7AFF")
        let ok = try #require(NSColor(named: "statusOkText", bundle: .hubDesign))
        #expect(hex(ok, .aqua) == "1E7B34")
    }

    @Test("Every colour set has light, dark and the two increased-contrast variants", arguments: HubColors.Token.allCases)
    func variants(_ token: HubColors.Token) throws {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/HubDesign/Resources/Assets.xcassets/Colors/\(token.rawValue).colorset/Contents.json")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let colors = try #require(json?["colors"] as? [[String: Any]])
        let appearances = colors.map { entry in
            ((entry["appearances"] as? [[String: String]]) ?? []).map { "\($0["appearance"]!)=\($0["value"]!)" }.sorted()
        }
        #expect(Set(appearances) == [[], ["luminosity=dark"], ["contrast=high"], ["contrast=high", "luminosity=dark"]])
    }

    @Test("Effort hue runs from 140 to 0")
    func effortHue() {
        #expect(EffortPalette(value: 1).hue == 140)
        #expect(EffortPalette(value: 10).hue == 0)
        #expect(abs(EffortPalette(value: 4).hue - 93.333) < 0.01)
        #expect(EffortPalette(value: 0).value == 1)
        #expect(EffortPalette(value: 14).value == 10)
    }

    @Test("Effort colour matches hsl(h, 70%, 40%) in light mode")
    func effortRGB() {
        let red = EffortPalette(value: 10).rgb(lightness: 0.40)
        #expect(abs(red.red - 0.68) < 0.001)
        #expect(abs(red.green - 0.12) < 0.001)
        #expect(abs(red.blue - 0.12) < 0.001)
        let green = EffortPalette(value: 1).rgb(lightness: 0.40)
        #expect(green.green > green.red && green.green > green.blue)
    }

    /// Text over a translucent fill over the screen and card backgrounds of both appearances.
    @Test("Quiet chips, pending chips and the stale banner keep 4.5:1 (DESIGN §14)")
    func contrastPairs() throws {
        let pendingText = try #require(NSColor(named: "statusPendingText", bundle: .hubDesign))
        let pending = try #require(NSColor(named: "statusPending", bundle: .hubDesign))
        let backgrounds: [(NSAppearance.Name, [RGB])] = [
            (.aqua, [RGB(1, 1, 1), RGB(0xF2, 0xF2, 0xF7, scale: 255)]),
            (.darkAqua, [RGB(0, 0, 0), RGB(0x1C, 0x1C, 0x1E, scale: 255)]),
        ]
        for (appearance, grounds) in backgrounds {
            let primary = appearance == .aqua ? RGB(0, 0, 0) : RGB(1, 1, 1)
            for ground in grounds {
                let quietFill = primary.over(ground, alpha: Chip.quietFillOpacity)
                let quiet = primary.over(quietFill, alpha: Chip.quietTextOpacity)
                #expect(quiet.contrast(with: quietFill) >= 4.5, "quiet chip, \(appearance.rawValue)")

                let text = rgb(pendingText, appearance)
                let bannerFill = rgb(pending, appearance).over(ground, alpha: SourceBanner.cautionFillOpacity)
                #expect(text.contrast(with: bannerFill) >= 4.5, "stale banner, \(appearance.rawValue)")
                let chipFill = rgb(pending, appearance).over(ground, alpha: 0.18)
                #expect(text.contrast(with: chipFill) >= 4.5, "pending chip, \(appearance.rawValue)")
            }
        }
    }

    /// U14: the label of a filled button (`hubProminentButton`) on the tint, in the four
    /// appearances, increased contrast included.
    @Test("onTint keeps 4.5:1 on the tint in every appearance")
    func onTintContrast() throws {
        let tint = try #require(NSColor(named: "tint", bundle: .hubDesign))
        let onTint = try #require(NSColor(named: "onTint", bundle: .hubDesign))
        let appearances: [NSAppearance.Name] = [
            .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
        ]
        for appearance in appearances {
            #expect(rgb(onTint, appearance).contrast(with: rgb(tint, appearance)) >= 4.5, "\(appearance.rawValue)")
        }
    }

    @Test("Section headers keep 4.5:1 on the plain and grouped backgrounds")
    func sectionHeaderContrast() {
        let backgrounds: [(RGB, [RGB])] = [
            (RGB(0, 0, 0), [RGB(1, 1, 1), RGB(0xF2, 0xF2, 0xF7, scale: 255)]),
            (RGB(1, 1, 1), [RGB(0, 0, 0), RGB(0x1C, 0x1C, 0x1E, scale: 255)]),
        ]
        for (primary, grounds) in backgrounds {
            for ground in grounds {
                let header = primary.over(ground, alpha: SectionHeaderColor.opacity)
                #expect(header.contrast(with: ground) >= 4.5)
            }
        }
    }

    private func rgb(_ color: NSColor, _ name: NSAppearance.Name) -> RGB {
        var result = RGB(0, 0, 0)
        NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
            let c = color.usingColorSpace(.sRGB)!
            result = RGB(c.redComponent, c.greenComponent, c.blueComponent)
        }
        return result
    }

    private func hex(_ color: NSColor, _ name: NSAppearance.Name) -> String {
        var result = ""
        NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
            let c = color.usingColorSpace(.sRGB)!
            result = String(format: "%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        }
        return result
    }
}

/// An sRGB colour with WCAG 2 relative luminance.
struct RGB {
    var r, g, b: Double

    init(_ r: Double, _ g: Double, _ b: Double, scale: Double = 1) {
        self.r = r / scale
        self.g = g / scale
        self.b = b / scale
    }

    func over(_ ground: RGB, alpha: Double) -> RGB {
        RGB(r * alpha + ground.r * (1 - alpha), g * alpha + ground.g * (1 - alpha), b * alpha + ground.b * (1 - alpha))
    }

    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

@Suite("Common strings")
struct CommonStringTests {
    @Test("The shared table ships in French and English")
    func cancel() {
        #expect(CommonCopy.cancel == "Annuler")
        HubLanguage.$pinned.withValue("en") {
            #expect(CommonCopy.cancel == "Cancel")
        }
    }
}
