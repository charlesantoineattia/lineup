import Foundation

/// The French words HubCore hands to the app, read from `Resources/Core.xcstrings`.
enum CoreText {
    static func string(_ value: String.LocalizationValue) -> String {
        String(localized: value, table: "Core", bundle: .module, locale: french)
    }

    static let french = Locale(identifier: "fr_FR")

    static let separator = " · "
}
