import Foundation

/// What a mail rule does to an email: file it in a folder, or flag it.
public enum MailRuleKind: String, LenientEnum, CaseIterable {
    case file, flag, unknown

    public static let unknownValue = MailRuleKind.unknown
}

/// The last email a rule handled, while it is in the 30 days of activity.
public struct MailRuleLast: Codable, Hashable, Sendable {
    public var subject: String
    public var from: String
    public var at: Date?

    public init(subject: String, from: String = "", at: Date? = nil) {
        self.subject = subject
        self.from = from
        self.at = at
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subject = try c.decodeIfPresent(String.self, forKey: .subject) ?? ""
        from = try c.decodeIfPresent(String.self, forKey: .from) ?? ""
        at = try c.decodeIfPresent(Date.self, forKey: .at)
    }

    enum CodingKeys: String, CodingKey {
        case subject, from, at
    }
}

/// A rule of the Mails screen (hub-api.md §25): a standing approval of `move_email` or
/// `flag_email`. `rule` is the hub's sentence; the folder, account and sender inside it are the
/// user's, shown as text only.
public struct MailRule: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var kind: MailRuleKind
    public var tool: String
    public var account: String
    public var folder: String?
    public var toAccount: String?
    public var sender: String?
    public var domain: String?
    public var rule: String
    /// A sender's or domain's rule: for now each of its emails is still proposed for one tap.
    public var proposes: Bool
    public var enabled: Bool
    public var source: GrantSource
    public var createdAt: Date?
    public var uses: Int
    public var lastUsedAt: Date?
    public var last: MailRuleLast?

    public init(
        id: String, kind: MailRuleKind, tool: String, account: String, folder: String? = nil, toAccount: String? = nil,
        sender: String? = nil, domain: String? = nil, rule: String, proposes: Bool = false, enabled: Bool = true,
        source: GrantSource = .app, createdAt: Date? = nil, uses: Int = 0, lastUsedAt: Date? = nil,
        last: MailRuleLast? = nil
    ) {
        self.id = id
        self.kind = kind
        self.tool = tool
        self.account = account
        self.folder = folder
        self.toAccount = toAccount
        self.sender = sender
        self.domain = domain
        self.rule = rule
        self.proposes = proposes
        self.enabled = enabled
        self.source = source
        self.createdAt = createdAt
        self.uses = uses
        self.lastUsedAt = lastUsedAt
        self.last = last
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        tool = try c.decodeIfPresent(String.self, forKey: .tool) ?? ""
        kind = try c.decodeIfPresent(MailRuleKind.self, forKey: .kind) ?? (tool == "flag_email" ? .flag : .file)
        account = try c.decodeIfPresent(String.self, forKey: .account) ?? ""
        folder = try c.decodeIfPresent(String.self, forKey: .folder)
        toAccount = try c.decodeIfPresent(String.self, forKey: .toAccount)
        sender = try c.decodeIfPresent(String.self, forKey: .sender)
        domain = try c.decodeIfPresent(String.self, forKey: .domain)
        rule = try c.decodeIfPresent(String.self, forKey: .rule) ?? ""
        // Absent: read from the rule itself, as the hub decides it.
        proposes = try c.decodeIfPresent(Bool.self, forKey: .proposes) ?? (sender != nil || domain != nil)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        source = try c.decodeIfPresent(GrantSource.self, forKey: .source) ?? .unknown
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        uses = try c.decodeIfPresent(Int.self, forKey: .uses) ?? 0
        lastUsedAt = try c.decodeIfPresent(Date.self, forKey: .lastUsedAt)
        last = try c.decodeIfPresent(MailRuleLast.self, forKey: .last)
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, tool, account, folder, sender, domain, rule, proposes, enabled, source, uses, last
        case toAccount = "to_account"
        case createdAt = "created_at"
        case lastUsedAt = "last_used_at"
    }
}

/// A sender's rule the code offers once its folder suggestion was accepted twice: « Toujours
/// ranger les mails de … dans « … » ? ». Only the user's tap answers it.
public struct MailRuleOffer: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var tool: String
    public var pattern: [String: String]
    public var sender: String?
    public var folder: String
    public var account: String
    public var toAccount: String
    public var question: String
    public var rule: String
    public var accepted: Int

    public init(
        id: String, tool: String = "move_email", pattern: [String: String] = [:], sender: String? = nil, folder: String,
        account: String, toAccount: String? = nil, question: String, rule: String = "", accepted: Int = 2
    ) {
        self.id = id
        self.tool = tool
        self.pattern = pattern
        self.sender = sender
        self.folder = folder
        self.account = account
        self.toAccount = toAccount ?? account
        self.question = question
        self.rule = rule
        self.accepted = accepted
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        tool = try c.decodeIfPresent(String.self, forKey: .tool) ?? "move_email"
        pattern = try c.decodeIfPresent([String: String].self, forKey: .pattern) ?? [:]
        sender = try c.decodeIfPresent(String.self, forKey: .sender)
        folder = try c.decodeIfPresent(String.self, forKey: .folder) ?? ""
        account = try c.decodeIfPresent(String.self, forKey: .account) ?? ""
        toAccount = try c.decodeIfPresent(String.self, forKey: .toAccount) ?? account
        question = try c.decodeIfPresent(String.self, forKey: .question) ?? ""
        rule = try c.decodeIfPresent(String.self, forKey: .rule) ?? ""
        accepted = try c.decodeIfPresent(Int.self, forKey: .accepted) ?? 0
    }

    enum CodingKeys: String, CodingKey {
        case id, tool, pattern, sender, folder, account, question, rule, accepted
        case toAccount = "to_account"
    }
}

/// `GET /mail/automations/rules`: the rules, the offers waiting, and whether rules apply at all
/// (`applying` is false while the standing approvals' own switch is off).
public struct MailRulesPage: Codable, Hashable, Sendable {
    public var applying: Bool
    public var rules: [MailRule]
    public var offers: [MailRuleOffer]

    public init(applying: Bool = true, rules: [MailRule] = [], offers: [MailRuleOffer] = []) {
        self.applying = applying
        self.rules = rules
        self.offers = offers
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        applying = try c.decodeIfPresent(Bool.self, forKey: .applying) ?? true
        rules = try c.decodeIfPresent([MailRule].self, forKey: .rules) ?? []
        offers = try c.decodeIfPresent([MailRuleOffer].self, forKey: .offers) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case applying, rules, offers
    }
}

/// One write done under a rule in the last 30 days. `subject` and `from` are the email's, as the
/// chat showed them; `done` is the hub's sentence ("Rangé dans « Factures »").
public struct MailAction: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var ruleID: String?
    public var kind: MailRuleKind
    public var account: String
    public var folder: String?
    public var toAccount: String?
    public var subject: String
    public var from: String
    public var done: String
    public var at: Date?
    public var undoable: Bool
    public var undoneAt: Date?

    public init(
        id: String, ruleID: String? = nil, kind: MailRuleKind = .file, account: String, folder: String? = nil,
        toAccount: String? = nil, subject: String, from: String = "", done: String, at: Date? = nil, undoable: Bool = false,
        undoneAt: Date? = nil
    ) {
        self.id = id
        self.ruleID = ruleID
        self.kind = kind
        self.account = account
        self.folder = folder
        self.toAccount = toAccount
        self.subject = subject
        self.from = from
        self.done = done
        self.at = at
        self.undoable = undoable
        self.undoneAt = undoneAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        ruleID = try c.decodeIfPresent(String.self, forKey: .ruleID)
        kind = try c.decodeIfPresent(MailRuleKind.self, forKey: .kind) ?? .file
        account = try c.decodeIfPresent(String.self, forKey: .account) ?? ""
        folder = try c.decodeIfPresent(String.self, forKey: .folder)
        toAccount = try c.decodeIfPresent(String.self, forKey: .toAccount)
        subject = try c.decodeIfPresent(String.self, forKey: .subject) ?? ""
        from = try c.decodeIfPresent(String.self, forKey: .from) ?? ""
        done = try c.decodeIfPresent(String.self, forKey: .done) ?? ""
        at = try c.decodeIfPresent(Date.self, forKey: .at)
        undoable = try c.decodeIfPresent(Bool.self, forKey: .undoable) ?? false
        undoneAt = try c.decodeIfPresent(Date.self, forKey: .undoneAt)
    }

    /// Undone already: shown as such, never undone twice.
    public var isUndone: Bool { undoneAt != nil }

    enum CodingKeys: String, CodingKey {
        case id, kind, account, folder, subject, from, done, at, undoable
        case ruleID = "rule_id"
        case toAccount = "to_account"
        case undoneAt = "undone_at"
    }
}

/// `GET /mail/automations/activity`: newest first, over `days` days.
public struct MailActivityPage: Codable, Hashable, Sendable {
    public var days: Int
    public var activity: [MailAction]

    public init(days: Int = 30, activity: [MailAction] = []) {
        self.days = days
        self.activity = activity
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        days = try c.decodeIfPresent(Int.self, forKey: .days) ?? 30
        activity = try c.decodeIfPresent([MailAction].self, forKey: .activity) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case days, activity
    }
}

/// `PATCH /mail/automations/rules/{id}`: paused or resumed.
public struct MailRuleSwitch: Codable, Hashable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) { self.enabled = enabled }
}

/// `PATCH /mail/automations/rules/{id}`'s answer.
public struct MailRuleResponse: Codable, Hashable, Sendable {
    public var rule: MailRule

    public init(rule: MailRule) { self.rule = rule }
}

/// `POST /mail/automations/offers/{id}`: the user's answer to an offer.
public struct MailOfferAnswer: Codable, Hashable, Sendable {
    public var accept: Bool

    public init(accept: Bool) { self.accept = accept }
}

/// The rule made when the offer was accepted, `nil` when declined.
public struct MailOfferResult: Codable, Hashable, Sendable {
    public var rule: MailRule?

    public init(rule: MailRule? = nil) { self.rule = rule }
}

/// `POST /mail/automations/activity/{id}/undo`'s answer: the action, with `undone_at` set.
public struct MailActionResponse: Codable, Hashable, Sendable {
    public var action: MailAction

    public init(action: MailAction) { self.action = action }
}
