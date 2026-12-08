import Foundation
import HubCore

/// The portrait (§21) and the dreams (§22), as hub_portrait.py and hub_dreams.py answer them:
/// every write answers the page or the night as it is now.
extension MockServer {
    func portraitRoute(_ request: MockRequest, parts: [String]) throws(APIError) -> MockResponse {
        switch (request.method, Self.shape(parts, words: ["portrait", "adopt", "drop", "adopted", "items", "facts"])) {
        case ("GET", "portrait"):
            return .json(db.portrait)

        case ("POST", "portrait/adopt"):
            let form = try request.decode(PortraitAdoption.self)
            guard let waiting = db.portrait.portrait?.waiting else {
                throw .server(status: 409, code: "nothing_waiting", detail: "No portrait waits to be adopted.")
            }
            guard form.rev == waiting.rev else { throw .changedElsewhere(current: Self.jsonValue(db.portrait.portrait)) }
            let ids = Set(waiting.sections.flatMap(\.items).map(\.id))
            if let unknown = (form.drop + Array(form.edits.keys)).first(where: { !ids.contains($0) }) {
                throw .invalid(field: form.drop.contains(unknown) ? "drop" : "edits", detail: "No line \(unknown).")
            }
            if form.edits.values.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.count > 300 }) {
                throw .invalid(field: "edits", detail: "edits is 1 to 300 characters.")
            }
            let sections = Self.edited(waiting.sections, drop: Set(form.drop), edits: form.edits)
            guard !sections.isEmpty else { throw .invalid(field: "drop", detail: "Every line is dropped: drop the portrait instead.") }
            let today = LocalDay(db.clock.today)
            db.portrait.portrait = Portrait(
                adopted: AdoptedPortrait(since: today, rev: Self.rev(of: sections), sections: sections), waiting: nil)
            return .json(db.portrait)

        case ("POST", "portrait/drop"):
            let form = try request.decode(PortraitRev.self)
            if let waiting = db.portrait.portrait?.waiting {
                guard form.rev == waiting.rev else { throw .changedElsewhere(current: Self.jsonValue(db.portrait.portrait)) }
                db.portrait.portrait?.waiting = nil
            }
            return .json(db.portrait)

        case ("DELETE", "portrait/adopted"):
            guard db.portrait.portrait != nil else { throw .notFound }
            db.portrait.portrait?.adopted = nil
            return .json(db.portrait)

        case ("PATCH", "portrait/items/*"), ("DELETE", "portrait/items/*"):
            guard let adopted = db.portrait.portrait?.adopted, adopted.sections.contains(where: { $0.items.contains { $0.id == parts[2] } })
            else { throw .notFound }
            var edits: [String: String] = [:]
            var drop: Set<String> = []
            if request.method == "PATCH" {
                let text = try request.decode(NightText.self).text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard (1...300).contains(text.count) else { throw .invalid(field: "text", detail: "text is 1 to 300 characters.") }
                edits[parts[2]] = text
            } else {
                drop.insert(parts[2])
            }
            let sections = Self.edited(adopted.sections, drop: drop, edits: edits)
            db.portrait.portrait?.adopted =
                sections.isEmpty ? nil : AdoptedPortrait(since: adopted.since, rev: Self.rev(of: sections), sections: sections)
            return .json(db.portrait)

        case ("PATCH", "portrait/facts/*"):
            guard let index = db.portrait.memory?.facts.firstIndex(where: { $0.id == parts[2] }) else { throw .notFound }
            let text = try request.decode(NightText.self).text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...300).contains(text.count) else { throw .invalid(field: "text", detail: "text is 1 to 300 characters.") }
            if text.localizedCaseInsensitiveContains("mot de passe") || text.localizedCaseInsensitiveContains("password") {
                throw .invalid(field: "text", detail: "Never keep passwords, keys or tokens in memory.")
            }
            let until = db.portrait.memory?.facts[index].until
            let fact = MemoryFact(id: "f_\(Self.digest(Data(text.utf8)))", text: text, since: LocalDay(db.clock.today), until: until)
            db.portrait.memory?.facts[index] = fact
            return .json(db.portrait)

        case ("DELETE", "portrait/facts/*"):
            guard let index = db.portrait.memory?.facts.firstIndex(where: { $0.id == parts[2] }) else { throw .notFound }
            db.portrait.memory?.facts.remove(at: index)
            return .json(db.portrait)

        default:
            throw .notFound
        }
    }

    func dreamsRoute(_ request: MockRequest, parts: [String]) throws(APIError) -> MockResponse {
        switch (request.method, Self.shape(parts, words: ["dreams", "answer", "facts", "idea"])) {
        case ("GET", "dreams"):
            if let raw = request.value("days") {
                guard let days = Int(raw), (1...90).contains(days) else { throw .badRequest(detail: "days is a whole number from 1 to 90.") }
            }
            return .json(db.dreams)

        case ("POST", "dreams/*/answer"):
            let answer = try Self.answer(request)
            return try changeNight(parts[1]) { night throws(APIError) in
                guard night.hasDream else { throw .notFound }
                night.answer = answer
            }

        case ("POST", "dreams/*/facts/*"):
            let answer = try Self.answer(request)
            let id = parts[3]
            var kept: (String, LocalDay)?
            let response = try changeNight(parts[1]) { night throws(APIError) in
                guard let index = night.facts.firstIndex(where: { $0.id == id }) else { throw .notFound }
                guard night.facts[index].answer == nil else {
                    throw .server(status: 409, code: "answered", detail: "This fact was already answered.")
                }
                night.facts[index].answer = answer
                if answer == .kept { kept = (night.facts[index].text, night.night) }
            }
            db.portrait.toKeep.removeAll { $0.id == id }
            if let (text, _) = kept {
                let fact = MemoryFact(id: "f_\(Self.digest(Data(text.utf8)))", text: text, since: LocalDay(db.clock.today))
                db.portrait.memory?.facts.append(fact)
            }
            return response

        case ("POST", "dreams/*/idea"):
            let answer = try Self.answer(request)
            return try changeNight(parts[1]) { night throws(APIError) in
                guard night.idea != nil else { throw .notFound }
                night.idea?.answer = answer
            }

        default:
            throw .notFound
        }
    }

    private func changeNight(_ raw: String, _ change: (inout Night) throws(APIError) -> Void) throws(APIError) -> MockResponse {
        guard let day = LocalDay(raw), let index = db.dreams.nights.firstIndex(where: { $0.night == day }) else { throw .notFound }
        var night = db.dreams.nights[index]
        try change(&night)
        db.dreams.nights[index] = night
        if db.dreams.lastNight?.night == day { db.dreams.lastNight = night }
        return .json(NightResponse(night: night))
    }

    private static func answer(_ request: MockRequest) throws(APIError) -> NightAnswer {
        let answer = try request.decode(NightAnswerForm.self).answer
        guard answer != .unknown else { throw .invalid(field: "answer", detail: "answer must be one of: kept, dropped.") }
        return answer
    }

    /// The sections without the lines `drop` names, with those `edits` names reworded (a new
    /// id, as the hub draws it from the words); a heading left empty goes.
    static func edited(_ sections: [PortraitSection], drop: Set<String>, edits: [String: String]) -> [PortraitSection] {
        sections.compactMap { section in
            let items = section.items.compactMap { item -> PortraitItem? in
                if drop.contains(item.id) { return nil }
                guard let text = edits[item.id] else { return item }
                return PortraitItem(id: "p_\(digest(Data(((section.title ?? "") + "\n" + text).utf8)))", text: text)
            }
            return items.isEmpty ? nil : PortraitSection(title: section.title, items: items)
        }
    }

    static func rev(of sections: [PortraitSection]) -> String {
        digest((try? HubJSON.encoder().encode(sections)) ?? Data())
    }

    static func jsonValue(_ value: some Encodable) -> JSONValue? {
        guard let data = try? HubJSON.encoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }
}
