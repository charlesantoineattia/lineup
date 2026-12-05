import Foundation

/// The words of the Live Activities (`LiveActivities.xcstrings`, in this package's bundle), read
/// in French whatever the process's language, as `CoreText` does.
public enum LiveActivityText {
    private static let french = Locale(identifier: "fr_FR")

    public static func string(_ value: String.LocalizationValue) -> String {
        String(localized: value, table: "LiveActivities", bundle: .module, locale: french)
    }
}
