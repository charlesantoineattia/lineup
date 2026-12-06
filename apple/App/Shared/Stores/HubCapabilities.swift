import Foundation
import HubAPI
import HubCore
import Observation

/// What the paired hub says about itself (`GET /about`) and which of its feature groups it
/// serves. A feature is hidden once the hub answered its list `404 not_found`, or when `/about`
/// lists the features and leaves it out; it shows again as soon as its list answers. Kept in the
/// app's defaults so a hidden tab does not flash at launch.
@Observable @MainActor
final class HubCapabilities {
    private(set) var about: HubAbout?
    private(set) var missing: Set<HubFeature>

    @ObservationIgnored private let defaults: UserDefaults?
    nonisolated private static let key = "lineup.hub-capabilities"

    /// The name last saved, for copy built outside the views (titles of places and sections).
    nonisolated static var savedAssistantName: String {
        let saved = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        return (saved?.about ?? HubAbout()).displayName
    }

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        let saved = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        about = saved?.about
        missing = saved?.missing ?? []
    }

    /// The assistant's name as the hub gives it, else "Assistant".
    var assistantName: String { (about ?? HubAbout()).displayName }

    func offers(_ feature: HubFeature) -> Bool { !missing.contains(feature) }

    /// Whether a place has something to show on this hub.
    func offers(_ place: Place) -> Bool {
        place.features.isEmpty || place.features.contains(where: offers)
    }

    func record(_ feature: HubFeature, served: Bool) {
        let changed = served ? missing.remove(feature) != nil : missing.insert(feature).inserted
        if changed { save() }
    }

    func update(_ about: HubAbout) {
        self.about = about
        if let listed = about.features {
            let known = Set(listed.compactMap(HubFeature.init(rawValue:)))
            missing = Set(HubFeature.allCases).subtracting(known)
        }
        save()
    }

    /// Asks the hub for `/about`; a hub without the route keeps the defaults.
    func refresh(using client: any HubClientProtocol) async {
        guard let about = try? await client.send(Routes.Hub.about()) else { return }
        update(about)
    }

    func forget() {
        about = nil
        missing = []
        defaults?.removeObject(forKey: Self.key)
    }

    private struct Saved: Codable, Sendable {
        var about: HubAbout?
        var missing: Set<HubFeature>
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(Saved(about: about, missing: missing)) else { return }
        defaults?.set(data, forKey: Self.key)
    }
}

extension Place {
    /// The hub features a place reads; empty for the places every hub has.
    var features: [HubFeature] {
        switch self {
        case .today, .timers: []
        case .knowledge: [.knowledge]
        case .pullRequests, .reviews, .pipelines, .issues: [.dev]
        case .proReminders, .persoReminders: [.reminders]
        case .handoffs: [.handoffs]
        case .sessions: [.sessions]
        case .sport, .recipes, .guides: [.guides]
        case .meals: [.meals]
        case .tasks: [.tasks]
        case .assistant: [.followups, .sentinel, .autonomy]
        case .places: [.location]
        }
    }
}
