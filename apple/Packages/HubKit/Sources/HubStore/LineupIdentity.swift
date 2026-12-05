import Foundation

/// The identifiers a build was configured with (`Config/Base.xcconfig`, overridden by the
/// gitignored `Config/Signing.xcconfig`), read from the running bundle's Info.plist so the app
/// and its extensions agree. Unit tests and previews, which have no such keys, get the defaults.
public enum LineupIdentity {
    public static let defaultAppGroup = "group.org.example.lineup"
    public static let defaultKeychainService = "org.example.lineup"

    /// The App Group shared by the app, the widgets and the notification extension.
    public static var appGroup: String { value(for: "LineupAppGroup") ?? defaultAppGroup }

    /// The Keychain service holding the pairing.
    public static var keychainService: String { value(for: "LineupKeychainService") ?? defaultKeychainService }

    static func value(for key: String, in bundle: Bundle = .main) -> String? {
        guard let value = bundle.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
    }
}
