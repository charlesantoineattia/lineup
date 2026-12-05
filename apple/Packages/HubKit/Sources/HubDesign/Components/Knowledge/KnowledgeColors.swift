import HubCore
import SwiftUI

#if os(macOS)
import AppKit
#endif

/// The `map.*` and `kb.*` tokens of DESIGN §7.12.12, in `Assets.xcassets/Knowledge`.
extension HubColors {
    public enum KnowledgeToken: String, CaseIterable, Sendable {
        case mapBackground, mapEdge, mapEdgeSimilar, mapHalo, mapPerso
        case kbProject, kbFeedback, kbFact, kbReference, kbDecision, kbOther
        case kbProjectText, kbFeedbackText, kbFactText, kbReferenceText, kbDecisionText, kbOtherText
    }

    public func color(_ token: KnowledgeToken) -> Color {
        Color(token.rawValue, bundle: .module)
    }

    /// Map background, and the colour the fog fades into.
    public var mapBackground: Color { color(.mapBackground) }
    /// Explicit links: `label` at 22%.
    public var mapEdge: Color { color(.mapEdge) }
    /// Proches: `label` at 12%.
    public var mapEdgeSimilar: Color { color(.mapEdgeSimilar) }
    /// Group halos: `label` at 5%; the ring colour under Increase Contrast.
    public var mapHalo: Color { color(.mapHalo) }
    /// Perso nodes in colour-by-space; Pro nodes take the tint.
    public var mapPerso: Color { color(.mapPerso) }

    /// A node's colour for its type.
    public func kb(_ category: KBCategory) -> Color {
        color(Self.token(category))
    }

    /// The type's word in its colour: the high-contrast value in light mode, so it reaches 4.5:1.
    public func kbText(_ category: KBCategory) -> Color {
        color(KnowledgeToken(rawValue: Self.token(category).rawValue + "Text") ?? .kbOtherText)
    }

    /// A node's colour for its space.
    public func map(_ space: Space) -> Color {
        space == .pro ? tint : mapPerso
    }

    static func token(_ category: KBCategory) -> KnowledgeToken {
        switch category {
        case .project: .kbProject
        case .feedback: .kbFeedback
        case .fact: .kbFact
        case .reference: .kbReference
        case .decision: .kbDecision
        case .other: .kbOther
        }
    }
}

extension Color {
    /// The colour's value in `environment`'s colour scheme and contrast, for drawing in a
    /// `Canvas`. On the Mac `resolve(in:)` reads asset colours under the app's appearance, not the
    /// environment's: a window in light on a Mac set to dark got the dark map colours.
    public func resolvedForDrawing(in environment: EnvironmentValues) -> Color.Resolved {
        #if os(macOS)
        let name: NSAppearance.Name = switch (environment.colorScheme, environment.colorSchemeContrast) {
        case (.dark, .increased): .accessibilityHighContrastDarkAqua
        case (.dark, _): .darkAqua
        case (_, .increased): .accessibilityHighContrastAqua
        default: .aqua
        }
        var resolved = resolve(in: environment)
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
            if let rgb = NSColor(self).usingColorSpace(.sRGB) {
                resolved = Color.Resolved(
                    colorSpace: .sRGB, red: Float(rgb.redComponent), green: Float(rgb.greenComponent),
                    blue: Float(rgb.blueComponent), opacity: Float(rgb.alphaComponent))
            }
        }
        return resolved
        #else
        return resolve(in: environment)
        #endif
    }
}

/// The SF Symbol of each kb type (DESIGN §7.12.5): colour is never the only carrier.
public enum KnowledgeSymbols {
    public static let section = "point.3.connected.trianglepath.dotted"
    public static let overview = "viewfinder"
    public static let fullScreen = "arrow.up.left.and.arrow.down.right"
    public static let exitFullScreen = "arrow.down.right.and.arrow.up.left"
    public static let filters = "line.3.horizontal.decrease"
    public static let list = "list.bullet"
    public static let map = "map"

    public static func type(_ type: String) -> String {
        switch type {
        case "project": "folder.fill"
        case "feedback": "bubble.left.fill"
        case "fact": "lightbulb.fill"
        case "reference": "book.closed.fill"
        case "decision": "checkmark.seal.fill"
        case "howto": "list.number"
        case "event": "calendar"
        case "person": "person.fill"
        case "user": "person.crop.circle.fill"
        default: "doc.text.fill"
        }
    }

    /// The source rows of "Groupes · Par source".
    public static func root(_ root: KBRoot) -> String {
        switch root {
        case .assistant: "sparkles"
        case .knowledge: "books.vertical"
        case .memory: "brain"
        case .memoryRepos: "arrow.triangle.branch"
        case .memoryFolders: "folder"
        case .unknown: "tray"
        }
    }

    public static func category(_ category: KBCategory) -> String {
        category == .other ? "square.grid.2x2.fill" : type(category.rawValue)
    }
}
