import AppIntents
import CoreSpotlight
import Foundation
import HubAPI
import HubCore
import HubStore

// The entities Siri, Shortcuts and Spotlight know (DESIGN §11.4). Their queries read the hub,
// or the App Group cache when it is out of reach, through `IntentRuntime`.

// MARK: Reminder

public struct ReminderEntity: AppEntity, IndexedEntity, Sendable {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Rappel")
    public static let defaultQuery = ReminderQuery()

    public let id: String
    public var title: String
    /// "aujourd'hui à 19:30", for the subtitle.
    public var when: String?
    public var space: Space

    public init(id: String, title: String, when: String? = nil, space: Space = .perso) {
        self.id = id
        self.title = title
        self.when = when
        self.space = space
    }

    /// A reminder dictated offline: its id is the waiting write's, under `pendingPrefix`, so
    /// no query mistakes it for a reminder of the hub.
    init(pending entryID: String, title: String, space: Space) {
        self.init(id: Self.pendingPrefix + entryID, title: title, when: WidgetCopy.string("widgets.reminder.pending"), space: space)
    }

    static let pendingPrefix = "pending:"

    public var isPending: Bool { id.hasPrefix(Self.pendingPrefix) }

    init(_ reminder: Reminder, now: Date) {
        let moment = reminder.state == .due ? reminder.onMoment : (reminder.nextMoment ?? reminder.onMoment)
        let date = moment.flatMap { $0.time == nil ? nil : $0.date(in: .current) }
        self.init(id: reminder.id, title: reminder.title, when: date.map { WidgetCopy.when($0, now: now) }, space: reminder.space)
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)",
            subtitle: when.map { "\($0)" },
            image: .init(systemName: "bell.fill"))
    }

    public var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        set.contentDescription = [WidgetCopy.string("widgets.spotlight.reminder"), when].compactMap { $0 }.joined(separator: " · ")
        set.keywords = [WidgetCopy.string("widgets.spotlight.reminder")]
        return set
    }
}

public struct ReminderQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [ReminderEntity.ID]) async throws -> [ReminderEntity] {
        let all = try await Self.load()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    public func entities(matching string: String) async throws -> [ReminderEntity] {
        try await Self.load().filter { $0.title.localizedStandardContains(string) }
    }

    public func suggestedEntities() async throws -> [ReminderEntity] {
        try await Self.load()
    }

    /// The open reminders, due first.
    static func load(runtime: IntentRuntime = .current()) async throws -> [ReminderEntity] {
        guard runtime.isConnected else { throw IntentFailure.unpaired }
        try runtime.require(.reminders)
        guard let snapshot = await runtime.freshest(.reminders, Routes.Reminders.list(), budget: .seconds(6)) else {
            throw IntentFailure.unavailable
        }
        let now = runtime.now
        return snapshot.value.reminders
            .filter { $0.state == .due || $0.state == .later }
            .sorted { ($0.state == .due ? 0 : 1, $0.next ?? $0.on) < ($1.state == .due ? 0 : 1, $1.next ?? $1.on) }
            .map { ReminderEntity($0, now: now) }
    }
}

// MARK: Guide (programmes, recipes, guides)

public enum GuideKindOption: String, AppEnum, Sendable {
    case workout
    case recipe
    case guide

    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Type de guide")

    public static let caseDisplayRepresentations: [GuideKindOption: DisplayRepresentation] = [
        .workout: DisplayRepresentation(title: "Programme", image: .init(systemName: "figure.run")),
        .recipe: DisplayRepresentation(title: "Recette", image: .init(systemName: "frying.pan")),
        .guide: DisplayRepresentation(title: "Guide", image: .init(systemName: "list.bullet.rectangle")),
    ]
}

public struct GuideEntity: AppEntity, IndexedEntity, Sendable {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Programme ou recette")
    public static let defaultQuery = GuideQuery()

    public let id: String
    public var title: String
    public var kind: GuideKindOption
    public var summary: String
    public var sessions: [String]

    public init(id: String, title: String, kind: GuideKindOption, summary: String = "", sessions: [String] = []) {
        self.id = id
        self.title = title
        self.kind = kind
        self.summary = summary
        self.sessions = sessions
    }

    init?(_ guide: GuideSummary) {
        let kind: GuideKindOption
        switch guide.kind {
        case .workout: kind = .workout
        case .recipe: kind = .recipe
        case .guide: kind = .guide
        case .unknown: return nil
        }
        self.init(id: guide.id, title: guide.title, kind: kind, summary: guide.description, sessions: guide.sessions ?? [])
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(kindName)", image: .init(systemName: symbol))
    }

    var kindName: String {
        switch kind {
        case .workout: WidgetCopy.string("widgets.spotlight.programme")
        case .recipe: WidgetCopy.string("widgets.spotlight.recipe")
        case .guide: WidgetCopy.string("widgets.spotlight.guide")
        }
    }

    var symbol: String {
        switch kind {
        case .workout: "figure.run"
        case .recipe: "frying.pan"
        case .guide: "list.bullet.rectangle"
        }
    }

    public var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        set.contentDescription = summary.isEmpty ? kindName : "\(kindName) · \(summary)"
        set.keywords = [kindName] + sessions
        return set
    }
}

public struct GuideQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [GuideEntity.ID]) async throws -> [GuideEntity] {
        let all = try await Self.load()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    public func entities(matching string: String) async throws -> [GuideEntity] {
        try await Self.load().filter { $0.title.localizedStandardContains(string) }
    }

    /// Programmes first: they are what "Démarrer la séance" asks for.
    public func suggestedEntities() async throws -> [GuideEntity] {
        try await Self.load().sorted { ($0.kind == .workout ? 0 : 1) < ($1.kind == .workout ? 0 : 1) }
    }

    static func load(runtime: IntentRuntime = .current()) async throws -> [GuideEntity] {
        guard runtime.isConnected else { throw IntentFailure.unpaired }
        try runtime.require(.guides)
        guard let snapshot = await runtime.freshest(.guides, Routes.Guides.list(), budget: .seconds(6)) else {
            throw IntentFailure.unavailable
        }
        return snapshot.value.guides.compactMap(GuideEntity.init)
    }
}

// MARK: Pull request

public struct PullRequestEntity: AppEntity, Sendable {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Pull request")
    public static let defaultQuery = PullRequestQuery()

    public let id: String
    public var number: Int
    public var repo: String
    public var title: String
    public var waiting: String

    public init(id: String, number: Int, repo: String, title: String, waiting: String = "") {
        self.id = id
        self.number = number
        self.repo = repo
        self.title = title
        self.waiting = waiting
    }

    /// Azure DevOps titles, repos and waiting text stay out of Siri and Shortcuts when
    /// "Masquer les titres Azure DevOps" is on, like the widget rows.
    init(_ pr: PullRequest, hideWork: Bool) {
        let hidden = hideWork && pr.host.isWork
        self.init(
            id: pr.id, number: pr.number,
            repo: hidden ? WidgetCopy.string("widgets.work.ref") : pr.repo,
            title: hidden ? WidgetCopy.string("widgets.work.title") : pr.title,
            waiting: hidden ? "" : pr.waiting)
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(repo) #\(number)",
            subtitle: "\(title)",
            image: .init(systemName: "arrow.triangle.pull"),
            synonyms: ["\(number)", "PR \(number)", "#\(number)", "\(repo) \(number)"])
    }
}

public struct PullRequestQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [PullRequestEntity.ID]) async throws -> [PullRequestEntity] {
        let all = try await Self.load()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    /// "412", "#412", "widgets 412" or words of the title.
    public func entities(matching string: String) async throws -> [PullRequestEntity] {
        let all = try await Self.load()
        let digits = string.filter(\.isNumber)
        if let number = Int(digits) {
            let byNumber = all.filter { $0.number == number }
            if !byNumber.isEmpty { return byNumber }
        }
        return all.filter { "\($0.repo) \($0.title)".localizedStandardContains(string) }
    }

    public func suggestedEntities() async throws -> [PullRequestEntity] {
        try await Self.load()
    }

    static func load(runtime: IntentRuntime = .current()) async throws -> [PullRequestEntity] {
        guard runtime.isConnected else { throw IntentFailure.unpaired }
        try runtime.require(.dev)
        guard let snapshot = await runtime.freshest(.dev, Routes.Dev.activity(), budget: .seconds(6)) else {
            throw IntentFailure.unavailable
        }
        let hideWork = await runtime.preferences.hideWorkTitles
        return snapshot.value.prs.filter { $0.status.isOpen }.map { PullRequestEntity($0, hideWork: hideWork) }
    }
}

// MARK: Session

public struct SessionEntity: AppEntity, IndexedEntity, Sendable {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Session")
    public static let defaultQuery = SessionQuery()

    public let id: String
    public var title: String
    public var place: String
    public var lastAt: Date?

    public init(id: String, title: String, place: String = "", lastAt: Date? = nil) {
        self.id = id
        self.title = title
        self.place = place
        self.lastAt = lastAt
    }

    init(_ session: SessionSummary) {
        self.init(
            id: session.id, title: session.displayTitle ?? WidgetCopy.string("widgets.session.untitled"),
            place: [session.repo, session.machine].compactMap { $0 }.joined(separator: " · "), lastAt: session.lastAt)
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)",
            subtitle: place.isEmpty ? nil : "\(place)",
            image: .init(systemName: "text.bubble"))
    }

    public var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        set.contentDescription = [WidgetCopy.string("widgets.spotlight.session"), place].filter { !$0.isEmpty }.joined(separator: " · ")
        set.contentModificationDate = lastAt
        return set
    }
}

public struct SessionQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [SessionEntity.ID]) async throws -> [SessionEntity] {
        let all = try await Self.recent()
        let known = identifiers.compactMap { id in all.first { $0.id == id } }
        return known.isEmpty ? identifiers.map { SessionEntity(id: $0, title: WidgetCopy.string("widgets.session.untitled")) } : known
    }

    public func entities(matching string: String) async throws -> [SessionEntity] {
        try await Self.search(string)
    }

    public func suggestedEntities() async throws -> [SessionEntity] {
        try await Self.recent()
    }

    static func recent(runtime: IntentRuntime = .current()) async throws -> [SessionEntity] {
        guard runtime.isConnected else { throw IntentFailure.unpaired }
        try runtime.require(.sessions)
        guard let snapshot = await runtime.freshest(.sessionsList, Routes.Sessions.list(limit: 50), budget: .seconds(6)) else {
            throw IntentFailure.unavailable
        }
        return snapshot.value.sessions.map(SessionEntity.init)
    }

    /// Full-text search runs on the server (`GET /sessions/search`), never on a cache.
    static func search(_ text: String, runtime: IntentRuntime = .current()) async throws -> [SessionEntity] {
        guard runtime.isConnected else { throw IntentFailure.unpaired }
        try runtime.require(.sessions)
        do {
            let result = try await runtime.repository.client.send(Routes.Sessions.search(text, limit: 10))
            return result.results.map { SessionEntity($0.session) }
        } catch {
            throw IntentFailure.unavailable
        }
    }
}
