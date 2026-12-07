import Foundation
import HubAPI

/// "Essayer sans hub": the app runs on the fixtures (`MockHubClient`), sends nothing anywhere,
/// and stays in the demo across launches until the person leaves it from Réglages or the
/// banner. App Review has no hub to pair with, so this is how it sees the app (guideline 2.1).
/// The choice lives in the app's own defaults, never in the App Group: the extensions keep
/// reading the real pairing.
public enum DemoMode {
    public static let defaultsKey = "lineup.demo-mode"

    public static func isOn(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: defaultsKey)
    }

    public static func enter(in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: defaultsKey)
    }

    public static func leave(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }

    /// What the app runs against at launch: the launch arguments first (`-HubMock 1` of
    /// screenshots and tests), then the demo the person chose, else the paired hub.
    public static func launchMode(arguments: [String], defaults: UserDefaults = .standard) -> HubMode {
        let mode = HubMode.from(arguments: arguments)
        if mode.isMock { return mode }
        return isOn(in: defaults) ? .mock(.demo) : .live
    }
}
