import Foundation
import HubAPI
import Observation

/// What was opened and searched lately, on this device only: the "Récents" of the palette and
/// the recent searches of Recherche.
@Observable @MainActor
final class SearchRecents {
    static let shared = SearchRecents()

    /// The mock's recents live in memory, seeded with fixture ids so screenshots show the section.
    static let mock: SearchRecents = {
        let defaults = UserDefaults(suiteName: "lineup.mock.search") ?? .standard
        defaults.removePersistentDomain(forName: "lineup.mock.search")
        defaults.set(["pr:widgets-412-117f2240", "guide:poulet-riz-brocoli", "note:acme-deploy-window"], forKey: itemsKey)
        defaults.set(["comptable", "importer", "promo"], forKey: queriesKey)
        return SearchRecents(defaults: defaults)
    }()

    static func `for`(_ model: AppModel) -> SearchRecents {
        if case .mock = model.mode { return mock }
        return shared
    }

    private(set) var items: [String]
    private(set) var queries: [String]
    @ObservationIgnored private let defaults: UserDefaults
    private static let itemsKey = "search.recent.items"
    private static let queriesKey = "search.recent.queries"
    private static let limit = 8

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = defaults.stringArray(forKey: Self.itemsKey) ?? []
        queries = defaults.stringArray(forKey: Self.queriesKey) ?? []
    }

    func opened(_ itemID: String) {
        items = Self.pushed(itemID, onto: items)
        defaults.set(items, forKey: Self.itemsKey)
    }

    func searched(_ query: String) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { return }
        queries = Self.pushed(text, onto: queries.filter { SearchMatcher.normalize($0) != SearchMatcher.normalize(text) })
        defaults.set(queries, forKey: Self.queriesKey)
    }

    func clearQueries() {
        queries = []
        defaults.removeObject(forKey: Self.queriesKey)
    }

    private static func pushed(_ value: String, onto list: [String]) -> [String] {
        Array(([value] + list.filter { $0 != value }).prefix(limit))
    }
}
