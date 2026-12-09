import Foundation
import HubCore

// What the assistant does by herself, as the hub answers it: the emails she follows up, the home
// sentinel's rules and devices, and the standing approvals.

extension MockServer {
    func followUpsRoute(_ request: MockRequest, parts: [String]) throws(APIError) -> MockResponse {
        switch (request.method, Self.shape(parts, words: ["followups", "settings"])) {
        case ("GET", "followups"):
            return .json(FollowUpsResponse(followups: db.followUps))

        case ("GET", "followups/settings"):
            return .json(db.followUpSettings)

        case ("PUT", "followups/settings"):
            let body = try request.decode([String: JSONValue].self)
            var settings = db.followUpSettings
            if let enabled = body["enabled"] {
                guard case .bool(let on) = enabled else { throw .invalid(field: "enabled", detail: "enabled must be true or false.") }
                settings.enabled = on
            }
            if let days = body["default_days"] { settings.defaultDays = try Self.days(days, field: "default_days") }
            db.followUpSettings = settings
            return .json(settings)

        case ("PATCH", "followups/*"):
            guard let index = db.followUps.firstIndex(where: { $0.id == parts[1] }) else { throw .notFound }
            let body = try request.decode([String: JSONValue].self)
            let sent = ["days", "due", "status"].filter { body[$0] != nil }
            guard sent.count == 1, let key = sent.first else {
                throw .invalid(field: sent.last ?? "status", detail: "Send one of days, due or status.")
            }
            var entry = db.followUps[index]
            if key == "status" {
                guard body["status"] == .string("dropped") else { throw .invalid(field: "status", detail: "status must be one of: dropped.") }
                if !entry.status.isClosed {
                    entry.status = .dropped
                    entry.closedAt = db.clock.now
                }
            } else {
                guard !entry.status.isClosed else {
                    throw .server(status: 409, code: "closed", detail: "This follow-up is over: it waits for nothing more.")
                }
                if key == "days" {
                    entry.days = try Self.days(body["days"] ?? .null, field: "days")
                    if let sentAt = entry.sentAt { entry.due = LocalDay(db.clock.day(of: sentAt))?.adding(days: entry.days) }
                } else {
                    guard case .string(let text) = body["due"], let day = LocalDay(text) else {
                        throw .invalid(field: "due", detail: "due must be \"YYYY-MM-DD\".")
                    }
                    guard entry.sentAt != nil else {
                        throw .invalid(field: "due", detail: "The day to ask is known once the email is sent: send days.")
                    }
                    entry.due = day
                }
                if entry.status == .asked {
                    entry.status = .waitingReply
                    entry.askedAt = nil
                }
            }
            db.followUps[index] = entry
            return .json(FollowUpResponse(followup: entry))

        default:
            throw .notFound
        }
    }

    func sentinelRoute(_ request: MockRequest, parts: [String]) throws(APIError) -> MockResponse {
        switch (request.method, Self.shape(parts, words: ["sentinel", "rules", "devices"])) {
        case ("GET", "sentinel"):
            return .json(db.sentinel)

        case ("PATCH", "sentinel/rules/*"):
            guard let index = db.sentinel.rules.firstIndex(where: { $0.id == parts[2] }) else { throw .notFound }
            let body = try request.decode([String: JSONValue].self)
            guard case .bool(let on) = body["enabled"] else { throw .invalid(field: "enabled", detail: "enabled must be true or false.") }
            db.sentinel.rules[index].enabled = on
            return .json(SentinelRuleResponse(rule: db.sentinel.rules[index]))

        case ("GET", "sentinel/devices"):
            let order: [NetworkDeviceStatus: Int] = [.new: 0, .flagged: 1, .known: 2]
            let sorted = db.networkDevices.sorted {
                let (a, b) = (order[$0.status] ?? 3, order[$1.status] ?? 3)
                return a != b ? a < b : ($0.lastSeen ?? .distantPast) > ($1.lastSeen ?? .distantPast)
            }
            return .json(NetworkDevicesResponse(devices: sorted))

        case ("PATCH", "sentinel/devices/*"):
            guard let index = db.networkDevices.firstIndex(where: { $0.mac == Self.mac(parts[2]) }) else { throw .notFound }
            let body = try request.decode([String: JSONValue].self)
            guard body["status"] != nil || body["label"] != nil else { throw .invalid(field: "status", detail: "Send status, label or both.") }
            var device = db.networkDevices[index]
            if let status = body["status"] {
                guard case .string(let raw) = status, let value = NetworkDeviceStatus(rawValue: raw), [.known, .flagged].contains(value) else {
                    throw .invalid(field: "status", detail: "status must be one of: known, flagged.")
                }
                device.status = value
            }
            switch body["label"] {
            case nil: break
            case .null?: device.label = nil
            case .string(let raw)?:
                let label = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard label.count <= NetworkDeviceUpdate.labelLimit else {
                    throw .invalid(field: "label", detail: "label is at most \(NetworkDeviceUpdate.labelLimit) characters.")
                }
                device.label = label.isEmpty ? nil : label
            default: throw .invalid(field: "label", detail: "label must be a string.")
            }
            db.networkDevices[index] = device
            return .json(NetworkDeviceResponse(device: device))

        case ("DELETE", "sentinel/devices/*"):
            db.networkDevices.removeAll { $0.mac == Self.mac(parts[2]) }
            return .noContent

        default:
            throw .notFound
        }
    }

    func autonomyRoute(_ request: MockRequest, parts: [String]) throws(APIError) -> MockResponse {
        switch (request.method, Self.shape(parts, words: ["autonomy", "settings", "grants"])) {
        case ("GET", "autonomy"):
            return .json(db.autonomy)

        case ("GET", "autonomy/settings"):
            return .json(db.autonomy.settings)

        case ("PUT", "autonomy/settings"):
            let body = try request.decode([String: JSONValue].self)
            var settings = db.autonomy.settings
            switch body["enabled"] {
            case nil, .null?: break
            case .bool(let on)?: settings.enabled = on
            default: throw .invalid(field: "enabled", detail: "enabled must be true or false.")
            }
            switch body["threshold"] {
            case nil, .null?: break
            case .number(let value)? where value == value.rounded() && AutonomySettings.thresholds.contains(Int(value)):
                settings.threshold = Int(value)
            default: throw .invalid(field: "threshold", detail: "threshold must be a whole number from 2 to 10.")
            }
            db.autonomy.settings = settings
            return .json(settings)

        case ("POST", "autonomy/grants"):
            let form = try request.decode(GrantForm.self)
            guard let eligible = db.autonomy.eligible.first(where: { $0.tool == form.tool }) else {
                throw .invalid(field: "tool", detail: "tool must be one of: \(db.autonomy.eligible.map(\.tool).joined(separator: ", ")).")
            }
            var pattern = form.pattern.mapValues { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            if form.tool == "move_email", pattern["to_account"] == nil { pattern["to_account"] = pattern["account"] }
            if let supplier = pattern["counterparty"] {
                pattern["counterparty"] = String(supplier.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().prefix(60))
            }
            // A filing rule may also fix the sender or its domain (§17): a narrower rule.
            let optional: Set<String> = form.tool == "move_email" ? ["sender", "domain"] : []
            let keys = Set(pattern.keys)
            let required = Set(eligible.patternKeys)
            guard required.isSubset(of: keys), keys.isSubset(of: required.union(optional)),
                pattern.values.allSatisfy({ (1...200).contains($0.count) })
            else {
                throw .invalid(
                    field: "pattern",
                    detail: "pattern of \(form.tool) holds exactly: \(eligible.patternKeys.joined(separator: ", ")), each a string of 1 to 200 characters.")
            }
            if let kept = db.autonomy.grants.first(where: { $0.tool == form.tool && $0.pattern == pattern }) {
                return .json(GrantResponse(grant: kept))
            }
            guard db.autonomy.grants.count < 50 else {
                throw .server(status: 409, code: "too_many", detail: "50 standing approvals at most: take one back first.")
            }
            let grant = StandingGrant(
                id: "g_\(db.nextHex(8))", tool: form.tool, label: eligible.label, pattern: pattern,
                rule: Self.rule(form.tool, pattern), source: .app, createdAt: db.clock.now)
            db.autonomy.grants.append(grant)
            db.autonomy.counting.removeAll { $0.tool == form.tool && $0.pattern == pattern }
            db.autonomy.declined.removeAll { $0.tool == form.tool && $0.pattern == pattern }
            return .json(GrantResponse(grant: grant), status: 201)

        case ("DELETE", "autonomy/grants/*"):
            if let index = db.autonomy.grants.firstIndex(where: { $0.id == parts[2] }) {
                let grant = db.autonomy.grants.remove(at: index)
                db.autonomy.declined.append(
                    DeclinedPattern(tool: grant.tool, pattern: grant.pattern, rule: grant.rule, declinedAt: db.clock.now))
            }
            return .noContent

        default:
            throw .notFound
        }
    }

    /// The Mails screen (§25): the rules paused, resumed or deleted, the offers answered, an
    /// action undone.
    func mailAutomationsRoute(_ request: MockRequest, parts: [String]) throws(APIError) -> MockResponse {
        switch (request.method, Self.shape(parts, words: ["mail", "automations", "rules", "offers", "activity", "undo"])) {
        case ("GET", "mail/automations/rules"):
            return .json(db.mailRules)

        case ("PATCH", "mail/automations/rules/*"):
            guard let index = db.mailRules.rules.firstIndex(where: { $0.id == parts[3] }) else { throw .notFound }
            let body = try request.decode([String: JSONValue].self)
            guard case .bool(let on) = body["enabled"] else { throw .invalid(field: "enabled", detail: "enabled must be true or false.") }
            db.mailRules.rules[index].enabled = on
            return .json(MailRuleResponse(rule: db.mailRules.rules[index]))

        case ("DELETE", "mail/automations/rules/*"):
            db.mailRules.rules.removeAll { $0.id == parts[3] }
            return .noContent

        case ("POST", "mail/automations/offers/*"):
            let body = try request.decode([String: JSONValue].self)
            guard case .bool(let accept) = body["accept"] else { throw .invalid(field: "accept", detail: "accept must be true or false.") }
            guard let index = db.mailRules.offers.firstIndex(where: { $0.id == parts[3] }) else { throw .notFound }
            let offer = db.mailRules.offers.remove(at: index)
            guard accept else { return .json(MailOfferResult()) }
            let rule = MailRule(
                id: "g_\(db.nextHex(8))", kind: .file, tool: offer.tool, account: offer.account, folder: offer.folder,
                toAccount: offer.toAccount, sender: offer.sender, rule: offer.rule, proposes: true, source: .app,
                createdAt: db.clock.now)
            db.mailRules.rules.insert(rule, at: 0)
            return .json(MailOfferResult(rule: rule))

        case ("GET", "mail/automations/activity"):
            return .json(db.mailActivity)

        case ("POST", "mail/automations/activity/*/undo"):
            guard let index = db.mailActivity.activity.firstIndex(where: { $0.id == parts[3] }) else { throw .notFound }
            guard db.mailActivity.activity[index].undoable, !db.mailActivity.activity[index].isUndone else {
                throw .server(status: 409, code: "not_undoable", detail: "This one can't be undone from here.")
            }
            db.mailActivity.activity[index].undoneAt = db.clock.now
            db.mailActivity.activity[index].undoable = false
            return .json(MailActionResponse(action: db.mailActivity.activity[index]))

        default:
            throw .notFound
        }
    }

    private static func days(_ value: JSONValue, field: String) throws(APIError) -> Int {
        guard case .number(let number) = value, number == number.rounded(), FollowUpSettings.days.contains(Int(number)) else {
            throw .invalid(field: field, detail: "\(field) is a whole number of days, 1 to 30.")
        }
        return Int(number)
    }

    /// The hub reads a MAC in any case, with `:` or `-`.
    private static func mac(_ text: String) -> String {
        text.uppercased().replacingOccurrences(of: "-", with: ":")
    }

    /// The rule as the hub words it (`autonomy.ELIGIBLE`).
    private static func rule(_ tool: String, _ pattern: [String: String]) -> String {
        let value = { (key: String) in pattern[key] ?? "" }
        switch tool {
        case "move_email":
            let since = value("account") != value("to_account") ? ", depuis \(value("account"))" : ""
            return "classer un mail dans « \(value("folder")) » (\(value("to_account")))\(since)"
        case "flag_email": return "signaler un mail (\(value("account")))"
        case "qonto_attach_file": return "joindre les justificatifs aux paiements « \(value("counterparty")) »"
        case "qonto_holding_attach_file": return "joindre les justificatifs aux paiements « \(value("counterparty")) » (holding)"
        case "complete_reminder": return "cocher un rappel de la liste « \(value("list")) »"
        default: return tool
        }
    }
}
