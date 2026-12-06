import AppKit
import HubCore
import SwiftUI
import Testing
@testable import HubDesign

@Suite("Knowledge tokens")
struct KnowledgeTokenTests {
    @Test("Every map and kb token resolves", arguments: HubColors.KnowledgeToken.allCases)
    func resolves(_ token: HubColors.KnowledgeToken) {
        #expect(NSColor(named: token.rawValue, bundle: .hubDesign) != nil)
    }

    @Test("Every colour set has light, dark and the two increased-contrast variants", arguments: HubColors.KnowledgeToken.allCases)
    func variants(_ token: HubColors.KnowledgeToken) throws {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/HubDesign/Resources/Assets.xcassets/Knowledge/\(token.rawValue).colorset/Contents.json")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let colors = try #require(json?["colors"] as? [[String: Any]])
        let appearances = colors.map { entry in
            ((entry["appearances"] as? [[String: String]]) ?? []).map { "\($0["appearance"]!)=\($0["value"]!)" }.sorted()
        }
        #expect(Set(appearances) == [[], ["luminosity=dark"], ["contrast=high"], ["contrast=high", "luminosity=dark"]])
    }

    @Test("Values of DESIGN §7.12.12")
    func values() throws {
        #expect(try hex("mapBackground", .aqua) == "F4F4F6")
        #expect(try hex("mapBackground", .darkAqua) == "0B0C10")
        #expect(try hex("kbProject", .aqua) == "2F6FDE")
        #expect(try hex("kbDecision", .darkAqua) == "E6C84A")
        #expect(try hex("mapPerso", .aqua) == "E8590C")
        // A type word in light mode takes the high-contrast value, for 4.5:1.
        #expect(try hex("kbProjectText", .aqua) == "0F4FB8")
    }

    @Test("Node colours reach 3:1 against the map background", arguments: KBCategory.allCases)
    func nodeContrast(_ category: KBCategory) throws {
        let token = HubColors.token(category).rawValue
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let ratio = try contrast(token, "mapBackground", appearance)
            #expect(ratio >= 3, "\(token) on mapBackground in \(appearance.rawValue): \(ratio)")
        }
    }

    @Test("Type words reach 4.5:1 on white and on the dark card", arguments: KBCategory.allCases)
    func textContrast(_ category: KBCategory) throws {
        let token = HubColors.token(category).rawValue + "Text"
        let light = try luminance(token, .aqua)
        #expect((1.05) / (light + 0.05) >= 4.5, "\(token) on white")
        let dark = try luminance(token, .darkAqua)
        // secondarySystemGroupedBackground in dark is #1C1C1E.
        let card = Self.relativeLuminance(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
        #expect((dark + 0.05) / (card + 0.05) >= 4.5, "\(token) on the dark card")
    }

    @Test("Each kb type has its symbol; unknown types fall back")
    func symbols() {
        #expect(KnowledgeSymbols.type("decision") == "checkmark.seal.fill")
        #expect(KnowledgeSymbols.type("user") == "person.crop.circle.fill")
        #expect(KnowledgeSymbols.type("whatever") == "doc.text.fill")
    }

    private func components(_ name: String, _ appearance: NSAppearance.Name) throws -> (Double, Double, Double) {
        let color = try #require(NSColor(named: name, bundle: .hubDesign))
        var result = (0.0, 0.0, 0.0)
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
            let c = color.usingColorSpace(.sRGB)!
            result = (c.redComponent, c.greenComponent, c.blueComponent)
        }
        return result
    }

    private func hex(_ name: String, _ appearance: NSAppearance.Name) throws -> String {
        let (r, g, b) = try components(name, appearance)
        return String(format: "%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    private func luminance(_ name: String, _ appearance: NSAppearance.Name) throws -> Double {
        let (r, g, b) = try components(name, appearance)
        return Self.relativeLuminance(red: r, green: g, blue: b)
    }

    private func contrast(_ a: String, _ b: String, _ appearance: NSAppearance.Name) throws -> Double {
        let la = try luminance(a, appearance), lb = try luminance(b, appearance)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    static func relativeLuminance(red: Double, green: Double, blue: Double) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}
