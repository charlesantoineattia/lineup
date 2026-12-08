import Foundation
import HubCore

/// The name of a cached snapshot (ARCHITECTURE §5). Each maps to `Cache/snapshots/<file>.json`.
public enum CacheKey: Hashable, Sendable, CustomStringConvertible {
    case overview(Scope)
    case dev
    case reminders
    case handoffs
    case tasks
    case guides
    case guide(id: String)
    /// A week of workout logs, by the Monday it starts on.
    case logs(weekStart: LocalDay)
    case meals(day: LocalDay)
    case sessionsList
    case session(id: String)
    case sessionMessages(id: String, page: Int)
    case knowledgeGraph
    case knowledgeNote(id: String)
    /// The latest page of the app's chat, shown at once and offline.
    case chat

    public var file: String {
        switch self {
        case .overview(let scope): "overview-\(scope.rawValue)"
        case .dev: "dev"
        case .reminders: "reminders"
        case .handoffs: "handoffs"
        case .tasks: "tasks"
        case .guides: "guides"
        case .guide(let id): "guide-\(Self.safe(id))"
        case .logs(let start): "logs-\(start)"
        case .meals(let day): "meals-\(day)"
        case .sessionsList: "sessions-list"
        case .session(let id): "session-\(Self.safe(id))"
        case .sessionMessages(let id, let page): "session-\(Self.safe(id))-messages-\(page)"
        case .knowledgeGraph: "kb-graph"
        case .knowledgeNote(let id): "kb-note-\(Self.safe(id))"
        case .chat: "chat-messages"
        }
    }

    public var description: String { file }

    /// Ids come from the server; anything outside `[A-Za-z0-9._-]` is replaced, so a key never
    /// leaves the snapshots folder.
    static func safe(_ id: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        let cleaned = String(id.prefix(120).map { allowed.contains($0) ? $0 : "_" })
        return cleaned.hasPrefix(".") ? "_" + cleaned.dropFirst() : cleaned
    }
}

/// How long a family of snapshots is kept (ARCHITECTURE §5, "Retention").
enum RetentionClass {
    /// Logs: 8 weeks after the week they start.
    case logs(LocalDay)
    /// Meals: 30 days.
    case meals(LocalDay)
    /// Transcripts and fiches: 30 days after they were last opened, and under the size cap.
    case opened
    /// Lists and overviews: replaced whole, never expired.
    case kept

    init(file: String) {
        if file.hasPrefix("logs-"), let day = LocalDay(file.dropFirst("logs-".count)) {
            self = .logs(day)
        } else if file.hasPrefix("meals-"), let day = LocalDay(file.dropFirst("meals-".count)) {
            self = .meals(day)
        } else if file.hasPrefix("session-") || file.hasPrefix("kb-note-") {
            self = .opened
        } else {
            self = .kept
        }
    }
}
