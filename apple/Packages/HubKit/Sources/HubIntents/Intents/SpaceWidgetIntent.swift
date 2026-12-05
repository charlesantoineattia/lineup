import AppIntents
import WidgetKit

/// The "Espace" parameter of the À traiter and Rappels du jour widgets (DESIGN §11.3).
public struct SpaceWidgetIntent: WidgetConfigurationIntent {
    public static let title: LocalizedStringResource = "Espace"
    public static let description = IntentDescription("Choisis l'espace que le widget montre : tout, Pro ou Perso.")

    @Parameter(title: "Espace", default: .all)
    public var space: SpaceOption

    public init() {}

    public init(space: SpaceOption) {
        self.space = space
    }
}
