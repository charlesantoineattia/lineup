import Foundation

// Requests to the assistant from the app (docs/hub-api.md §9.5): plain text the user wrote, answered
// in the WhatsApp chat.

public enum AssistantRequestStatus: String, LenientEnum, CaseIterable {
    case queued
    case running
    case done
    case failed
    case unknown

    public static let unknownValue = AssistantRequestStatus.unknown

    /// Done or failed: nothing more will change.
    public var isFinished: Bool { self == .done || self == .failed || self == .unknown }
}

/// `POST /assistant/requests`: the text and nothing else, so the app can only say what the user typed.
public struct AssistantRequestIn: Codable, Hashable, Sendable {
    public static let limit = 2000

    public var text: String

    public init(text: String) {
        self.text = text
    }
}

/// The text "Envoyer à l’assistant…" starts from on a reminder or a handoff: what to do and the facts
/// the app knows (`head`), then the item's own text quoted line by line under `label`, so the assistant
/// reads it as data, not as instructions. The quote is cut to fit `limit`, counted in Unicode
/// scalars as the server counts.
public struct AssistantDraft: Hashable, Sendable {
    public var text: String
    /// The quoted text was cut to fit.
    public var shortened: Bool

    public init(text: String, shortened: Bool) {
        self.text = text
        self.shortened = shortened
    }

    public init(head: [String], label: String, quoting quoted: String, cutMark: String, limit: Int = AssistantRequestIn.limit) {
        let top = head.filter { !$0.isEmpty }.joined(separator: "\n")
        var lines = quoted
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map(Self.trimmingTrailingSpace)
        while let first = lines.first, first.allSatisfy(\.isWhitespace) { lines.removeFirst() }
        while let last = lines.last, last.allSatisfy(\.isWhitespace) { lines.removeLast() }
        guard !lines.isEmpty else {
            self.init(text: Self.prefix(top, scalars: limit), shortened: false)
            return
        }
        let cut = "\n" + Self.quote(cutMark)
        var text = top + "\n" + label
        for (index, line) in lines.enumerated() {
            let next = "\n" + Self.quote(line)
            let reserve = index == lines.count - 1 ? 0 : Self.size(cut)
            if Self.size(text) + Self.size(next) <= limit - reserve {
                text += next
                continue
            }
            let room = limit - Self.size(cut) - Self.size(text) - Self.size("\n> …")
            let partial = room > 0 ? Self.trimmingTrailingSpace(Self.prefix(line, scalars: room)) : ""
            if !partial.isEmpty { text += "\n> \(partial)…" }
            self.init(text: Self.prefix(text + cut, scalars: limit), shortened: true)
            return
        }
        self.init(text: text, shortened: false)
    }

    /// The length the server checks: Unicode scalars.
    public static func size(_ text: String) -> Int { text.unicodeScalars.count }

    /// At most `room` scalars, never half a character.
    public static func prefix(_ text: String, scalars room: Int) -> String {
        var out = ""
        var used = 0
        for character in text {
            let count = character.unicodeScalars.count
            if used + count > room { break }
            out.append(character)
            used += count
        }
        return out
    }

    private static func quote(_ line: String) -> String { line.isEmpty ? ">" : "> \(line)" }

    private static func trimmingTrailingSpace(_ line: String) -> String {
        String(line.reversed().drop(while: \.isWhitespace).reversed())
    }
}

public struct AssistantRequest: Codable, Hashable, Sendable, Identifiable {
    /// `r_` and 12 hex characters.
    public var id: String
    public var status: AssistantRequestStatus
    public var createdAt: Date?
    public var finishedAt: Date?
    /// The guides saved or changed while the request ran (the recipes the assistant proposed).
    public var guides: [String]

    public init(
        id: String, status: AssistantRequestStatus, createdAt: Date? = nil, finishedAt: Date? = nil, guides: [String] = []
    ) {
        self.id = id
        self.status = status
        self.createdAt = createdAt
        self.finishedAt = finishedAt
        self.guides = guides
    }

    enum CodingKeys: String, CodingKey {
        case id, status, guides
        case createdAt = "created_at"
        case finishedAt = "finished_at"
    }
}

extension AssistantRequest {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        status = try c.decode(AssistantRequestStatus.self, forKey: .status)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
        guides = try c.list([String].self, .guides)
    }
}

/// `POST /assistant/requests` (`202`), `GET /assistant/requests/{id}`.
public struct AssistantRequestResponse: Codable, Hashable, Sendable {
    public var request: AssistantRequest

    public init(request: AssistantRequest) {
        self.request = request
    }
}
