import Foundation

// Assistant tasks, "Tâches de l’assistant" (docs/hub-api.md §6.3).

public enum AssistantTaskState: String, LenientEnum, CaseIterable {
    case due
    case later
    case past
    case unknown

    public static let unknownValue = AssistantTaskState.unknown
}

/// A task an assistant runs by itself (`Task` would shadow Swift's concurrency `Task`).
public struct AssistantTask: Codable, Hashable, Sendable, Identifiable, SpaceScoped {
    public var id: String
    public var rev: String
    public var space: Space
    /// Whose task it is (`assistant`).
    public var agent: String
    public var state: AssistantTaskState
    public var title: String
    public var on: String
    public var until: String?
    public var every: String?
    public var times: [String]?
    public var next: String?
    public var done: String?
    /// Its message gathers the findings of other tasks due at its times.
    public var digest: Bool
    /// How many tasks the digest gathers; `nil` when it is not a digest.
    public var digestOf: Int?
    /// The digest this task's findings go into.
    public var foldedInto: String?
    public var closed: String?
    public var details: String

    public init(
        id: String, rev: String = "", space: Space = .perso, agent: String = "assistant",
        state: AssistantTaskState = .later, title: String, on: String, until: String? = nil,
        every: String? = nil, times: [String]? = nil, next: String? = nil, done: String? = nil,
        digest: Bool = false, digestOf: Int? = nil, foldedInto: String? = nil, closed: String? = nil,
        details: String = ""
    ) {
        self.id = id
        self.rev = rev
        self.space = space
        self.agent = agent
        self.state = state
        self.title = title
        self.on = on
        self.until = until
        self.every = every
        self.times = times
        self.next = next
        self.done = done
        self.digest = digest
        self.digestOf = digestOf
        self.foldedInto = foldedInto
        self.closed = closed
        self.details = details
    }

    enum CodingKeys: String, CodingKey {
        case id, rev, space, agent, state, title, on, until, every, times, next, done, digest, closed, details
        case digestOf = "digest_of"
        case foldedInto = "folded_into"
    }

    public var onMoment: LocalMoment? { LocalMoment(on) }
    public var nextMoment: LocalMoment? { next.flatMap { LocalMoment($0) } }
    public var repeats: Bool { every != nil }
}

/// `GET /tasks`
public struct TasksResponse: Codable, Hashable, Sendable {
    public var tasks: [AssistantTask]
    public var sources: Sources

    public init(tasks: [AssistantTask] = [], sources: Sources = Sources()) {
        self.tasks = tasks
        self.sources = sources
    }
}

/// `POST /tasks/{id}/skip`, `/cancel`, `PUT /tasks/{id}/space`
public struct TaskResponse: Codable, Hashable, Sendable {
    public var task: AssistantTask

    public init(task: AssistantTask) {
        self.task = task
    }
}

/// `PUT /tasks/{id}/space`: "Déplacer vers Pro / Perso".
public struct SpaceChange: Codable, Hashable, Sendable {
    public var space: Space

    public init(space: Space) {
        self.space = space
    }
}
