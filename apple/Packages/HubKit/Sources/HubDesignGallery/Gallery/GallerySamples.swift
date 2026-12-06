import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import HubDesign

/// Invented sample data for the gallery. Copy is French because the components ship in French.
enum GallerySamples {
    /// The gallery's clock, so every capture reads the same ages.
    static let now = Date.now

    static func ago(minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    static let imageLoader = HubImageLoader { name in
        switch name {
        case "slow":
            try await Task.sleep(for: .seconds(3600))
            throw CancellationError()
        case "broken":
            try await Task.sleep(for: .milliseconds(300))
            throw URLError(.badServerResponse)
        default:
            try await Task.sleep(for: .milliseconds(150))
            return renderSample(named: name)
        }
    }

    /// A picture drawn in code: the brand's line over a gradient whose hues follow the name.
    static func renderSample(named name: String) -> Data {
        let width = 960, height = 640
        let hues: [String: (CGFloat, CGFloat)] = [
            "lagoon": (0.50, 0.62), "sunset": (0.02, 0.10), "dusk": (0.68, 0.75), "meadow": (0.28, 0.40),
        ]
        let (top, bottom) = hues[name] ?? (0.66, 0.70)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let colors = [hsb(top, 0.55, 0.95), hsb(bottom, 0.75, 0.55)] as CFArray
        let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(height)), end: CGPoint(x: CGFloat(width), y: 0), options: [])
        let line = LineupLine(start: -200).path(in: CGRect(x: 200, y: -80, width: 800, height: 800))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.addPath(line.cgPath)
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.85))
        context.setLineWidth(112 * 800 / 1024)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
        let image = context.makeImage()!
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    private static func hsb(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat) -> CGColor {
        let i = Int(h * 6) % 6
        let f = h * 6 - floor(h * 6)
        let p = b * (1 - s), q = b * (1 - f * s), t = b * (1 - (1 - f) * s)
        let (r, g, bl): (CGFloat, CGFloat, CGFloat) = switch i {
        case 0: (b, t, p)
        case 1: (q, b, p)
        case 2: (p, b, t)
        case 3: (p, q, b)
        case 4: (t, p, b)
        default: (b, p, q)
        }
        return CGColor(srgbRed: r, green: g, blue: bl, alpha: 1)
    }

    static let handoff = """
    ## Objectif

    Finir le **système de design** de Lineup et le brancher sur l'app : jetons, composants, galerie.

    ## Où ça en est

    - Les couleurs ont leurs variantes clair, sombre et contraste élevé.
    - `ItemRow` couvre les PR, les rappels et les sessions.
    - [x] Galerie sur l'iPhone Duo plié et déplié
    - [ ] Captures Mac depuis la cible de test

    ## Décisions

    1. Les âges viennent de la table `Common`.
    2. Le Markdown est rendu nativement, voir [[design-system|la fiche du design]] et [[fiche-perdue]].
    """

    static let handoffBlocks = """
    > Les sorties d'outils ne sont pas conservées.

    ```sh
    xcodebuild -project Lineup.xcodeproj -scheme Lineup-iOS build
    ```

    | Écran | Plié | Déplié |
    |---|---|---|
    | Aujourd'hui | une colonne | deux panneaux |
    | Rappels | liste | liste et détail |
    """

    static let thirdParty = """
    Selon [la documentation](https://example.com/docs), le **cache** se vide tout seul après 30 jours.
    """

    static func wikiResolver(_ name: String) -> URL? {
        name == "design-system" ? URL(string: "hub://note/design-system") : nil
    }

    /// The values of DESIGN §12.1, shown beside each swatch.
    static let hexes: [HubColors.Token: (light: String, dark: String)] = [
        .tint: ("#5856D6", "#7D7AFF"),
        .onTint: ("#FFFFFF", "#0E0D24"),
        .statusAttention: ("#FF3B30", "#FF453A"),
        .statusAttentionText: ("#D70015", "#FF453A"),
        .statusPending: ("#FFCC00", "#FFD60A"),
        .statusPendingText: ("#A04800", "#FFD60A"),
        .statusOk: ("#34C759", "#30D158"),
        .statusOkText: ("#1E7B34", "#30D158"),
        .domainSport: ("#E8590C", "#FF7A1A"),
        .domainMeals: ("#248A3D", "#34C759"),
        .domainRecipes: ("#00877E", "#00C7BE"),
        .domainGuides: ("#007AFF", "#0A84FF"),
        .domainReminders: ("#C76A00", "#FF9F0A"),
        .domainHandoffs: ("#AF52DE", "#BF5AF2"),
        .timerAlarm: ("#FF9500", "#FF9F0A"),
        .assistantText: ("#4B49C8", "#A5A3FF"),
        .runnerBackground: ("#0B0C10", "#0B0C10"),
    ]
}
