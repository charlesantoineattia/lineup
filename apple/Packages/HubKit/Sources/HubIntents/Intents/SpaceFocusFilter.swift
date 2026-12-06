import AppIntents
import Foundation
import HubCore
import HubStore
import WidgetKit

/// "Espace affiché" (DESIGN §2.2): the only automatic scope change. A Work Focus shows Pro
/// and silences Perso notifications, a personal Focus does the reverse.
///
/// When a Focus ends the system runs the filter again with its parameters unset: `space` has
/// no default, so nil means "no filter" and the scope from before the Focus comes back.
///
/// The filter never writes the preferences file (the app's in-memory copy would overwrite it,
/// see `PendingWrites`): it records the change in `FocusScope`, which the app applies (A7).
///
/// Notifications are matched on their `filterCriteria`: `pro` or `perso` for those of one
/// space, `any` for those that must always come through (timers, workout steps). One with no
/// criteria at all is let through too, so a timer whose notification forgot it still rings.
public struct SpaceFocusFilter: SetFocusFilterIntent {
    public static let title: LocalizedStringResource = "Espace affiché"
    public static let description = IntentDescription("Montre l'espace Pro ou Perso pendant cette Concentration et fait taire les notifications de l'autre.")

    @Parameter(title: "Espace")
    public var space: SpaceOption?

    @Parameter(title: "Faire taire l'autre espace", default: true)
    public var silencesOtherSpace: Bool

    public init() {}

    public var displayRepresentation: DisplayRepresentation {
        guard let space else { return DisplayRepresentation(title: "Espace inchangé") }
        let name = SpaceOption.caseDisplayRepresentations[space]?.title ?? "\(space.rawValue)"
        return DisplayRepresentation(
            title: "\(name)",
            subtitle: silencesOtherSpace && space != .all ? "Notifications de l'autre espace en silence" : nil)
    }

    public var appContext: FocusFilterAppContext {
        guard silencesOtherSpace, let shown = space?.scope.space else { return FocusFilterAppContext() }
        return FocusFilterAppContext(notificationFilterPredicate: FocusScope.notificationPredicate(showing: shown))
    }

    public func perform() async throws -> some IntentResult {
        if let space {
            FocusScope.apply(space.scope)
        } else {
            FocusScope.end()
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// The scope a Focus asks for, kept in the App Group for the app to apply (A7):
///
/// - `active`: the scope to show while a Focus filter is on, nil otherwise. Intents use it as
///   the scope "the app is in".
/// - `takeChange(current:)`: on activation and on `scopeDidChange`, the app passes the scope it
///   shows and gets the one to switch to, if any. The first call after a Focus starts records
///   `current` as the scope to come back to; the call after it ends returns that scope.
public enum FocusScope {
    /// Posted in the process that ran the filter; `userInfo["scope"]` is the `Scope` raw value,
    /// absent when the Focus ended.
    public static let scopeDidChange = Notification.Name("lineup.focus-scope")

    /// The `filterCriteria` of a notification that every Focus lets through.
    public static let anySpaceCriteria = "any"

    private static let activeKey = "lineup.focus-scope"
    private static let beforeKey = "lineup.focus-scope.before"
    private static let pendingKey = "lineup.focus-scope.pending"

    private static var defaults: UserDefaults? { UserDefaults(suiteName: StorageLocation.appGroup) }

    public static var active: Scope? {
        defaults?.string(forKey: activeKey).flatMap(Scope.init(rawValue:))
    }

    static func notificationPredicate(showing space: Space) -> NSPredicate {
        NSPredicate(format: "SELF == nil OR SELF IN %@", [space.rawValue, anySpaceCriteria, ""])
    }

    static func apply(_ scope: Scope) {
        defaults?.set(scope.rawValue, forKey: activeKey)
        defaults?.set(scope.rawValue, forKey: pendingKey)
        NotificationCenter.default.post(name: scopeDidChange, object: nil, userInfo: ["scope": scope.rawValue])
    }

    static func end() {
        defaults?.removeObject(forKey: activeKey)
        if let before = defaults?.string(forKey: beforeKey) {
            defaults?.set(before, forKey: pendingKey)
        } else {
            defaults?.removeObject(forKey: pendingKey)
        }
        defaults?.removeObject(forKey: beforeKey)
        NotificationCenter.default.post(name: scopeDidChange, object: nil)
    }

    /// The scope to switch to now, once; nil when there is nothing to change.
    public static func takeChange(current: Scope) -> Scope? {
        guard let defaults, let raw = defaults.string(forKey: pendingKey), let target = Scope(rawValue: raw) else { return nil }
        defaults.removeObject(forKey: pendingKey)
        if active != nil, defaults.string(forKey: beforeKey) == nil {
            defaults.set(current.rawValue, forKey: beforeKey)
        }
        return target == current ? nil : target
    }
}
