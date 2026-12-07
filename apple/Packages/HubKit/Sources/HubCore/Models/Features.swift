import Foundation

/// One optional feature of the hub as `GET /features` lists it (hub-api.md §2.5): whether it
/// is on, whether the app may switch it, and what the server needs otherwise.
public struct FeatureState: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    /// In the language asked (`?lang=fr`).
    public var label: String
    public var setting: String
    public var on: Bool
    /// What `.env` says, before any switch made in the app.
    public var isDefaultOn: Bool
    /// Listed by `GET /about` now.
    public var served: Bool
    public var switchable: Bool
    /// What to set up on the server when the app cannot turn it on.
    public var missing: String?
    /// Part of the change waits for the server's next start.
    public var restartNeeded: Bool

    public var id: String { name }

    /// The app's own feature, when it knows it (`kb` is `.knowledge`).
    public var feature: HubFeature? { HubFeature(rawValue: name) }

    public init(
        name: String, label: String, setting: String = "", on: Bool, isDefaultOn: Bool = true, served: Bool,
        switchable: Bool, missing: String? = nil, restartNeeded: Bool = false
    ) {
        self.name = name
        self.label = label
        self.setting = setting
        self.on = on
        self.isDefaultOn = isDefaultOn
        self.served = served
        self.switchable = switchable
        self.missing = missing
        self.restartNeeded = restartNeeded
    }

    enum CodingKeys: String, CodingKey {
        case name, label, setting, on, served, switchable, missing
        case isDefaultOn = "default"
        case restartNeeded = "restart_needed"
    }

    /// What waits for the server's next start, if anything.
    public var pendingRestart: PendingRestart? {
        guard restartNeeded else { return nil }
        if !on { return .stillUsedUntilRestart }
        return served ? .assistantAfterRestart : .showsAfterRestart
    }

    public enum PendingRestart: Sendable, Hashable {
        /// Turned on: it shows once the server starts again.
        case showsAfterRestart
        /// On in the app now; the assistant's own part comes with the next start.
        case assistantAfterRestart
        /// Hidden now; the assistant keeps using it until the next start.
        case stillUsedUntilRestart
    }
}

public struct FeatureList: Codable, Hashable, Sendable {
    public var features: [FeatureState]

    public init(features: [FeatureState]) {
        self.features = features
    }
}

public struct FeatureAnswer: Codable, Hashable, Sendable {
    public var feature: FeatureState

    public init(feature: FeatureState) {
        self.feature = feature
    }
}

public struct FeatureSwitch: Codable, Hashable, Sendable {
    public var on: Bool

    public init(on: Bool) {
        self.on = on
    }
}

extension HubFeature {
    /// The feature an item of the overview belongs to; `nil` for a kind every hub has.
    public init?(attention item: AttentionItem) {
        switch item.kind {
        case .pr, .review, .build, .issue: self = .dev
        case .reminder: self = .reminders
        case .handoff: self = .handoffs
        case .task: self = .tasks
        case .unknown:
            guard item.reason == .estimated else { return nil }
            self = .meals
        }
    }

    /// The feature a `hub://<kind>` link opens (`meals`, `workout`, `note`); `nil` for the
    /// app's own screens (today, timers, pairing).
    public init?(linkKind kind: String) {
        switch kind {
        case "meals": self = .meals
        case "workout", "guide", "log": self = .guides
        case "pr", "review", "run", "issue": self = .dev
        case "reminder": self = .reminders
        case "handoff": self = .handoffs
        case "session": self = .sessions
        case "note": self = .knowledge
        default: return nil
        }
    }
}

extension Overview {
    /// The overview without what belongs to a feature turned off on the hub, so no section,
    /// card or row of Aujourd'hui leads to a screen that is not there.
    public func offered(_ offers: (HubFeature) -> Bool) -> Overview {
        func kept(_ items: [AttentionItem]) -> [AttentionItem] {
            items.filter { item in HubFeature(attention: item).map(offers) ?? true }
        }
        var copy = self
        copy.attention = kept(attention)
        let removed = attention.filter { item in !copy.attention.contains(item) }
        copy.counts.attention = max(0, counts.attention - removed.count)
        copy.counts.proAttention = max(0, counts.proAttention - removed.filter { $0.space == .pro }.count)
        copy.counts.persoAttention = max(0, counts.persoAttention - removed.filter { $0.space == .perso }.count)
        copy.running = kept(running)
        copy.news = kept(news)
        copy.sinceYesterday = kept(sinceYesterday)
        copy.ready = kept(ready)
        if !offers(.reminders) { copy.today.remindersLater = [] }
        if !offers(.tasks) { copy.today.tasks = [] }
        if !offers(.meals) { copy.today.meals = nil }
        if !offers(.guides) { copy.today.lastWorkout = nil }
        if !offers(.sessions) { copy.recentSessions = [] }
        return copy
    }
}
