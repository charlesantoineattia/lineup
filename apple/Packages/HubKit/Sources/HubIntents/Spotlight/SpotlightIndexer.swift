import AppIntents
import CoreSpotlight
import Foundation
import HubAPI
import HubCore
import HubStore

/// Core Spotlight over programmes, recipes, guides, open reminders and session titles
/// (DESIGN §11.4), as App Intents entities so a result opens through their `OpenIntent`.
/// A Pro reminder or session is indexed like the rest: Spotlight is the device owner's.
public struct SpotlightIndexer: Sendable {
    /// `LINEUP_ID_PREFIX`: an unpairing clears the index an earlier build of the same
    /// identity filled.
    public static var indexName: String { LineupIdentity.idPrefix }

    let runtime: IntentRuntime

    public init(runtime: IntentRuntime = .current()) {
        self.runtime = runtime
    }

    public struct Counts: Sendable, Hashable {
        public var guides = 0
        public var reminders = 0
        public var sessions = 0
    }

    /// Replaces what was indexed with what the hub (or the cache) holds now. A source that
    /// cannot be read keeps its previous entries.
    @discardableResult
    public func reindex() async -> Counts {
        guard runtime.isConnected else { return Counts() }
        let index = CSSearchableIndex(name: Self.indexName)
        var counts = Counts()
        if let guides = try? await GuideQuery.load(runtime: runtime) {
            try? await index.deleteAppEntities(ofType: GuideEntity.self)
            try? await index.indexAppEntities(guides)
            counts.guides = guides.count
        }
        if let reminders = try? await ReminderQuery.load(runtime: runtime) {
            try? await index.deleteAppEntities(ofType: ReminderEntity.self)
            try? await index.indexAppEntities(reminders)
            counts.reminders = reminders.count
        }
        if let sessions = try? await SessionQuery.recent(runtime: runtime) {
            try? await index.deleteAppEntities(ofType: SessionEntity.self)
            try? await index.indexAppEntities(sessions)
            counts.sessions = sessions.count
        }
        return counts
    }

    /// Unpairing: nothing of the hub stays searchable.
    public func removeAll() async {
        try? await CSSearchableIndex(name: Self.indexName).deleteAllSearchableItems()
    }
}
