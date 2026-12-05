import Foundation
import HubIntents
import WidgetKit

/// Core Spotlight indexing of programmes, recipes, guides, reminders and session titles
/// (DESIGN §11.4). It reads the hub itself through `IntentRuntime`, so no feature calls it;
/// the shell calls `reindex()` after a refresh and `removeAll()` on unpairing.
///
/// Created once per launch by `AppModel`, it also records the app's mode for the widgets and
/// controls, which cannot see the launch arguments (demo mode on `-HubMock 1`).
@MainActor
final class Spotlight {
    private var running: Task<Void, Never>?
    private var lastIndexed: Date?

    init() {
        IntentRuntime.recordAppLaunch()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// At most once every ten minutes; a call while one runs waits for it.
    func reindex() async {
        if let running { return await running.value }
        if let lastIndexed, Date().timeIntervalSince(lastIndexed) < 600 { return }
        let task = Task.detached(priority: .utility) {
            _ = await SpotlightIndexer().reindex()
            // Siri's parameterised phrases ("Ouvrir la PR 412") only know the entities read
            // at the last update.
            LineupShortcuts.updateAppShortcutParameters()
        }
        running = task
        await task.value
        running = nil
        lastIndexed = Date()
    }

    func removeAll() async {
        running?.cancel()
        running = nil
        lastIndexed = nil
        await SpotlightIndexer().removeAll()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
