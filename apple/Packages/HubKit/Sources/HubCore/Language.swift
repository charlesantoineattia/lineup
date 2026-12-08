import Foundation

/// The language the app speaks, and the locale its dates and numbers follow (ARCHITECTURE §11).
///
/// It is the one the app's bundle picked from the person's languages, so the per-app language of
/// Settings works, and English when none of theirs is offered. Every table, the package's ones
/// included, is read in that language through `Bundle.inAppLanguage`.
public enum HubLanguage {
    /// The languages of the catalogs, as `.lproj` names.
    public static let supported = ["en", "fr", "es", "zh-Hans"]

    /// A language set for the current task, with its usual region: tests read the copy of one
    /// language whatever the machine's (`HubLanguage.$pinned.withValue("en") { … }`).
    @TaskLocal public static var pinned: String?

    public static var current: String { pinned ?? chosen }

    public static var isFrench: Bool { current == "fr" }

    /// Dates, numbers and plurals: the person's region with the app's language. A pinned language
    /// takes its usual region, so a test reads the same on every machine.
    public static var locale: Locale {
        guard let pinned else { return deviceLocale }
        return Locale(identifier: usualLocale[pinned] ?? pinned)
    }

    /// The language as the hub's `lang` query takes it ("fr", "en", "es", "zh").
    public static var code: String { languageCode }

    /// The language part of the code, as speech voices name it ("fr", "en", "zh").
    public static var languageCode: String { String(current.prefix(2)) }

    static let usualLocale = ["fr": "fr_FR", "en": "en_US", "es": "es_ES", "zh-Hans": "zh_CN"]

    /// What `Bundle.main` chose. A process whose main bundle has no catalog of the app's
    /// (`swift test`) speaks French, the language the tests were written in.
    static let chosen: String = {
        let main = Bundle.main
        guard main.localizations.contains("fr") else { return "fr" }
        let first = main.preferredLocalizations.first.map(base) ?? "en"
        return supported.contains(first) ? first : "en"
    }()

    static let deviceLocale: Locale = {
        guard Bundle.main.localizations.contains("fr") else { return Locale(identifier: "fr_FR") }
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(identifier: chosen)
        return Locale(components: components)
    }()

    /// "zh-Hans" stays whole, "en-GB" and "fr-CA" become "en" and "fr".
    static func base(_ localization: String) -> String {
        localization.hasPrefix("zh") ? localization : String(localization.prefix(2))
    }
}

extension Bundle {
    /// This bundle's tables in the language the app speaks: its `.lproj` for that language, or
    /// the bundle itself when it has none.
    public var inAppLanguage: Bundle {
        let language = HubLanguage.current
        guard let path = path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path) else { return self }
        return bundle
    }
}

/// The assistant's name (set on the hub) as each language's copy puts it after a word.
public enum AssistantName {
    /// After « de »: « d’Alma » in French, "Alma’s" in English, the name alone elsewhere.
    public static func of(_ name: String) -> String {
        switch HubLanguage.current {
        case "fr": French.before(.de, name)
        case "en": "\(name)’s"
        default: name
        }
    }

    /// After « que »: « qu’Alma » in French, the name alone elsewhere.
    public static func that(_ name: String) -> String {
        HubLanguage.isFrench ? French.before(.que, name) : name
    }
}
