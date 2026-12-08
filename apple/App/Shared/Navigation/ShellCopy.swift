import Foundation
import HubCore
import HubDesign

/// The shell's own words (`Shell.xcstrings`, owned by A7): tabs, places, hub summaries, the
/// compose menu, the Mac toolbar and sidebar foot.
enum ShellCopy {
    static func string(_ key: String) -> String {
        String(localized: String.LocalizationValue(key), table: "Shell", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    /// A key with arguments, plurals included: `text("shell.summary.notes \(count)")`.
    static func text(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Shell", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    static var soon: String { string("shell.placeholder.soon") }
    static var appName: String { string("shell.app.name") }

    static func hub(_ space: HubCore.Space) -> String { string("shell.hub.\(space.rawValue)") }
    static func tab(_ tab: Router.Tab) -> String { string("shell.tab.\(tab.rawValue)") }
}
