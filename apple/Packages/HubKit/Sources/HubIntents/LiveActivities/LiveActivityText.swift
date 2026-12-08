import Foundation
import HubCore

/// The words of the Live Activities (`LiveActivities.xcstrings`, in this package's bundle), read
/// in the app's language, as `CoreText` does.
public enum LiveActivityText {
    public static func string(_ value: String.LocalizationValue) -> String {
        String(localized: value, table: "LiveActivities", bundle: Bundle.module.inAppLanguage, locale: HubLanguage.locale)
    }
}
