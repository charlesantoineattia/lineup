import Foundation
import HubCore

// Where the user is (§15): the zones, the last position and the zone transitions; the
// app's own places and the tasks waiting for a zone.

extension MockServer {
    func locationRoute(_ request: MockRequest, parts: [String], ifMatch: String?) throws(APIError) -> MockResponse {
        switch (request.method, Self.shape(parts, words: ["location", "zones", "transitions", "tasks", "run", "enabled", "history", "settings"])) {
        case ("GET", "location/zones"):
            return .json(LocationZonesResponse(zones: db.locationZones, sources: Self.sources))

        case ("GET", "location"):
            return .json(LocationResponse(location: db.location))

        case ("POST", "location/zones"):
            let form = try Self.checked(request.decode(LocationPlaceForm.self))
            guard db.locationZones.count < 20 else {
                throw .server(status: 409, code: "too_many", detail: "iOS watches 20 places at most.")
            }
            try checkName(form.name, but: nil)
            let zone = LocationZone(
                id: Self.unique(Self.slug(form.name), taken: Set(db.locationZones.map(\.id))), name: form.name,
                latitude: form.latitude, longitude: form.longitude, radiusM: form.radiusM.rounded(), home: false,
                source: .app, editable: true)
            db.locationZones.append(zone)
            return .json(LocationZoneResponse(zone: zone), status: 201)

        case ("PUT", "location/zones/*"):
            let index = try placeIndex(parts[2])
            let form = try Self.checked(request.decode(LocationPlaceForm.self))
            try checkName(form.name, but: parts[2])
            let old = db.locationZones[index].name
            db.locationZones[index].name = form.name
            db.locationZones[index].latitude = form.latitude
            db.locationZones[index].longitude = form.longitude
            db.locationZones[index].radiusM = form.radiusM.rounded()
            for task in db.locationTasks.indices where db.locationTasks[task].placeNames.contains(old) {
                let names = db.locationTasks[task].placeNames.map { $0 == old ? form.name : $0 }
                db.locationTasks[task].zoneNames = names
                db.locationTasks[task].zoneName = names[0]
                db.locationTasks[task].rev = db.nextHex()
            }
            return .json(LocationZoneResponse(zone: db.locationZones[index]))

        case ("DELETE", "location/zones/*"):
            guard db.locationZones.contains(where: { $0.id == parts[2] }) else { return .noContent }
            let index = try placeIndex(parts[2])
            let zone = db.locationZones.remove(at: index)
            // As the hub: a task loses the place, and goes with the last of its places.
            for task in db.locationTasks.indices.reversed() where db.locationTasks[task].placeIDs.contains(zone.id) {
                let ids = db.locationTasks[task].placeIDs.filter { $0 != zone.id }
                if ids.isEmpty {
                    db.locationTasks.remove(at: task)
                } else {
                    db.locationTasks[task] = placed(db.locationTasks[task], ids: ids)
                }
            }
            return .noContent

        case ("GET", "location/tasks"):
            return .json(ZoneTasksResponse(tasks: db.locationTasks))

        case ("POST", "location/tasks"):
            let form = try request.decode(ZoneTaskForm.self)
            let ids = try taskZones(form).map(\.id)
            let task = placed(
                ZoneTask(
                    id: Self.unique("\(db.clock.today)-\(Self.slug(form.title))", taken: Set(db.locationTasks.map(\.id))),
                    rev: db.nextHex(), zone: nil, zoneName: "", kind: form.kind,
                    title: form.title.trimmingCharacters(in: .whitespacesAndNewlines),
                    request: form.request.trimmingCharacters(in: .whitespacesAndNewlines), until: form.until,
                    enabled: form.enabled, builtin: false),
                ids: ids)
            db.locationTasks.append(task)
            return .json(ZoneTaskResponse(task: task), status: 201)

        case ("PUT", "location/tasks/*/enabled"):
            guard let index = db.locationTasks.firstIndex(where: { $0.id == parts[2] }) else { throw .notFound }
            let body = try request.decode(ZoneTaskSwitch.self)
            db.locationTasks[index].enabled = body.enabled
            if !db.locationTasks[index].isBuiltin { db.locationTasks[index].rev = db.nextHex() }
            return .json(ZoneTaskResponse(task: db.locationTasks[index]))

        case ("PUT", "location/tasks/*"):
            guard let index = db.locationTasks.firstIndex(where: { $0.id == parts[2] }),
                !db.locationTasks[index].isBuiltin
            else { throw .notFound }
            let current = db.locationTasks[index]
            try Self.checkRev(ifMatch, current: current, rev: current.rev)
            let form = try request.decode(ZoneTaskForm.self)
            let ids = try taskZones(form).map(\.id)
            let task = placed(
                ZoneTask(
                    id: current.id, rev: db.nextHex(), zone: nil, zoneName: "", kind: form.kind,
                    title: form.title.trimmingCharacters(in: .whitespacesAndNewlines),
                    request: form.request.trimmingCharacters(in: .whitespacesAndNewlines), until: form.until,
                    enabled: form.enabled, builtin: false),
                ids: ids)
            db.locationTasks[index] = task
            return .json(ZoneTaskResponse(task: task))

        case ("POST", "location/tasks/*/run"):
            guard let task = db.locationTasks.first(where: { $0.id == parts[2] && !$0.isBuiltin }) else { throw .notFound }
            return .json(ZoneTaskRunResponse(task: task, startedAt: db.clock.now), status: 202)

        case ("DELETE", "location/tasks/*"):
            if db.locationTasks.contains(where: { $0.id == parts[2] && $0.isBuiltin }) { throw .notFound }
            db.locationTasks.removeAll { $0.id == parts[2] }
            return .noContent

        case ("PUT", "location"):
            let fix = try request.decode(LocationFix.self)
            keep(fix)
            return .json(LocationResponse(location: db.location))

        case ("POST", "location/transitions"):
            let body = try request.decode(ZoneTransitionIn.self)
            guard let zone = db.locationZones.first(where: { $0.id == body.zone }) else {
                throw .invalid(field: "zone", detail: "zone must be the id of one of GET /location/zones.")
            }
            if let fix = body.position { keep(fix) }
            // As the hub: an enter after an enter of the same zone is dropped.
            if db.location.transitions.first(where: { $0.zone == zone.id })?.kind == body.kind.rawValue {
                return .json(LocationResponse(location: db.location))
            }
            let kept = LocationState.Transition(zone: zone.id, name: zone.name, home: zone.home, kind: body.kind.rawValue, at: body.at)
            db.location.transitions = Array(([kept] + db.location.transitions).prefix(20))
            return .json(LocationResponse(location: db.location))

        case ("GET", "location/history"):
            return try .json(historyPage(request))

        case ("GET", "location/settings"):
            return .json(historySettings)

        case ("PUT", "location/settings"):
            let form = try request.decode(LocationHistorySettingsForm.self)
            guard form.historyDays != nil || form.lostPhoneHours != nil else {
                throw .invalid(field: "history_days", detail: "history_days or lost_phone_hours is required.")
            }
            if let hours = form.lostPhoneHours {
                guard (0...72).contains(hours) else {
                    throw .invalid(field: "lost_phone_hours", detail: "lost_phone_hours must be a whole number from 0 to 72.")
                }
                db.lostPhoneHours = hours
            }
            if let days = form.historyDays {
                guard (0...366).contains(days) else {
                    throw .invalid(field: "history_days", detail: "history_days must be a whole number from 0 to 366.")
                }
                db.locationHistoryDays = days
                let oldest = db.clock.now.addingTimeInterval(-Double(days) * 86_400)
                db.locationStays.removeAll { days == 0 || $0.end < oldest }
            }
            return .json(historySettings)

        case ("DELETE", "location"):
            db.location = LocationState()
            db.locationStays = []
            return .noContent

        default:
            throw .notFound
        }
    }

    static let sources = ["significant", "region", "manual", "continuous", "visit"]

    private var historySettings: LocationHistorySettings {
        LocationHistorySettings(
            historyDays: db.locationHistoryDays, lostPhoneHours: db.lostPhoneHours, maxLostPhoneHours: 72)
    }

    /// As the hub: the stays of the period, newest first, `limit` at a time.
    private func historyPage(_ request: MockRequest) throws(APIError) -> LocationHistoryPage {
        func instant(_ key: String) throws(APIError) -> Date? {
            guard let text = request.query[key]?.first else { return nil }
            guard let date = Instant.parse(text) else {
                throw .invalid(field: key, detail: "\(key) must be an ISO 8601 instant with its time zone.")
            }
            return date
        }
        let days = db.locationHistoryDays
        let to = try instant("to") ?? db.clock.now
        let oldest = db.clock.now.addingTimeInterval(-Double(days) * 86_400)
        let from = max(try instant("from") ?? to.addingTimeInterval(-Double(min(3, max(days, 1))) * 86_400), oldest)
        let limit = request.query["limit"]?.first.flatMap { Int($0) } ?? 200
        guard (1...1000).contains(limit) else { throw .invalid(field: "limit", detail: "limit must be a number from 1 to 1000.") }
        let inside = days == 0 ? [] : db.locationStays.filter { $0.start < to && $0.end >= from }
        let page = Array(inside.prefix(limit))
        return LocationHistoryPage(
            stays: page, from: from, to: to, nextTo: inside.count > limit ? page.last?.start : nil,
            retentionDays: days, pending: page.filter { $0.zone == nil && $0.address == nil && !$0.isMove }.count)
    }

    /// As the hub: a position recorded before the one kept is answered, not kept.
    private func keep(_ fix: LocationFix) {
        if let kept = db.location.last, fix.recordedAt < kept.recordedAt { return }
        db.location.last = Self.last(of: fix, now: db.clock.now)
    }

    /// An app place's index; a place of the configuration is read-only.
    private func placeIndex(_ id: String) throws(APIError) -> Int {
        guard let index = db.locationZones.firstIndex(where: { $0.id == id }) else { throw .notFound }
        guard db.locationZones[index].editable else {
            throw .server(status: 409, code: "read_only", detail: "This place comes from the hub's configuration.")
        }
        return index
    }

    private func checkName(_ name: String, but id: String?) throws(APIError) {
        let slug = Self.slug(name)
        if db.locationZones.contains(where: { $0.id != id && ($0.name.lowercased() == name.lowercased() || $0.id == slug) }) {
            throw .nameTaken
        }
    }

    /// The task on these places, in order: its first one repeated as `zone`, as the hub.
    private func placed(_ task: ZoneTask, ids: [String]) -> ZoneTask {
        var task = task
        let zones = ids.compactMap { id in db.locationZones.first { $0.id == id } }
        task.zones = zones.map(\.id)
        task.zoneNames = zones.map(\.name)
        task.zone = zones.first?.id
        task.zoneName = zones.first?.name ?? ""
        return task
    }

    private func taskZones(_ form: ZoneTaskForm) throws(APIError) -> [LocationZone] {
        var zones: [LocationZone] = []
        for id in form.zones.isEmpty ? [form.zone] : form.zones {
            guard let zone = db.locationZones.first(where: { $0.id == id }) else {
                throw .invalid(field: "zones", detail: "zones must list ids of GET /location/zones.")
            }
            if !zones.contains(zone) { zones.append(zone) }
        }
        guard !zones.isEmpty else {
            throw .invalid(field: "zones", detail: "zones must list ids of GET /location/zones.")
        }
        guard !form.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw .invalid(field: "title", detail: "title is required.")
        }
        guard !form.request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw .invalid(field: "request", detail: "request is required.")
        }
        return zones
    }

    private static func checked(_ form: LocationPlaceForm) throws(APIError) -> LocationPlaceForm {
        var form = form
        form.name = form.name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard (1...60).contains(form.name.count) else { throw .invalid(field: "name", detail: "name is required.") }
        guard (-90...90).contains(form.latitude) else { throw .invalid(field: "latitude", detail: "latitude must be a number between -90 and 90.") }
        guard (-180...180).contains(form.longitude) else {
            throw .invalid(field: "longitude", detail: "longitude must be a number between -180 and 180.")
        }
        guard (100...5000).contains(form.radiusM) else {
            throw .invalid(field: "radius_m", detail: "radius_m must be a number between 100 and 5000.")
        }
        return form
    }

    private static func last(of fix: LocationFix, now: Date) -> LocationState.Last {
        LocationState.Last(
            latitude: fix.latitude, longitude: fix.longitude, accuracyM: fix.accuracyM,
            recordedAt: fix.recordedAt, receivedAt: now, source: fix.source.rawValue, battery: fix.battery)
    }
}
