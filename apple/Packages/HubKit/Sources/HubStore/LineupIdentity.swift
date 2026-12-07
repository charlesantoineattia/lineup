import Foundation

/// The identifiers a build was configured with (`Config/Base.xcconfig`, overridden by the
/// gitignored `Config/Signing.xcconfig`), read from the running bundle's Info.plist so the app
/// and its extensions agree. Unit tests and previews, which have no such keys, get the defaults.
///
/// Each one keeps something on the device: the App Group holds the cache and the outbox, the
/// Keychain service the pairing, and the id prefix names the widgets, controls and the
/// Spotlight index the system has kept. A build installed over another one keeps all of it only
/// when every value matches (ARCHITECTURE §0).
public enum LineupIdentity {
    public static let defaultAppGroup = "group.org.example.lineup"
    public static let defaultKeychainService = "org.example.lineup"
    public static let defaultIDPrefix = "lineup"

    /// The App Group shared by the app, the widgets and the notification extension.
    public static var appGroup: String { value(for: "LineupAppGroup") ?? defaultAppGroup }

    /// The Keychain service holding the pairing.
    public static var keychainService: String { value(for: "LineupKeychainService") ?? defaultKeychainService }

    /// The prefix of the widget and control kinds, the Spotlight index and the Home Screen quick
    /// action types (`LINEUP_ID_PREFIX`).
    public static var idPrefix: String { value(for: "LineupIDPrefix") ?? defaultIDPrefix }

    /// `<prefix>.<name>`: a widget kind, a control kind, a quick action type.
    public static func scoped(_ name: String, prefix: String = idPrefix) -> String {
        "\(prefix).\(name)"
    }

    static func value(for key: String, in bundle: Bundle = .main) -> String? {
        guard let value = bundle.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
    }
}
