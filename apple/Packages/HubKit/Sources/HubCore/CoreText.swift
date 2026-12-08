import Foundation

/// The words HubCore hands to the app, read from `Resources/Core.xcstrings`.
enum CoreText {
    static func string(_ value: String.LocalizationValue) -> String {
        String(localized: value, table: "Core", bundle: Bundle.module.inAppLanguage, locale: locale)
    }

    static var locale: Locale { HubLanguage.locale }

    static let separator = " · "
}
