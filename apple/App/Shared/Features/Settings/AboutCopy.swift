import Foundation
import HubCore
import HubDesign

/// À propos's links to the publisher's privacy policy and support page (`About.xcstrings`).
enum AboutCopy {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "About", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }
}
