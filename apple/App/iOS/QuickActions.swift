import Observation
import UIKit

/// The Home Screen quick actions (DESIGN §3.1): the compose entries of `Info.plist`, handed to
/// the shell, which opens them as the compose menu does.
@Observable @MainActor
final class QuickActions {
    static let shared = QuickActions()

    var pending: ComposeMenu.Entry?

    func perform(_ item: UIApplicationShortcutItem) -> Bool {
        guard let entry = ComposeMenu.Entry(shortcutType: item.type) else { return false }
        pending = entry
        return true
    }
}

/// Receives the quick action that launched the app, and gives every scene the delegate that
/// receives the ones chosen while it runs.
final class LineupAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let item = options.shortcutItem { _ = QuickActions.shared.perform(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = LineupSceneDelegate.self
        return configuration
    }
}

final class LineupSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem) async -> Bool {
        QuickActions.shared.perform(shortcutItem)
    }
}
