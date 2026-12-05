import CryptoKit
import Foundation
import HubCore
import HubFixtures

// Guides, workout logs, exercise history, meals and images (`docs/hub-api.md` §9).

extension MockServer {
    func guidesRoute(_ request: MockRequest, parts: [String], ifMatch: String?) throws(APIError) -> MockResponse {
        let clock = db.clock
        let id = parts.count > 1 ? parts[1] : ""
        switch (request.method, Self.shape(parts, words: ["guides", "logs", "exercises", "history", "restore"])) {
        case ("PUT", "guides/*"):
            return try updateGuide(id, request, ifMatch: ifMatch)

        case ("DELETE", "guides/*"):
            return try deleteGuide(id, ifMatch: ifMatch)

        case ("POST", "guides/*/restore"):
            return try restoreGuide(id)

        case ("GET", "guides"):
            let summaries = db.guides.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }.map { guide in
                GuideSummary(
                    id: guide.id, kind: guide.kind, title: guide.title, description: guide.description,
                    updatedAt: guide.updatedAt, sessions: guide.kind == .workout ? guide.sessions.map(\.name) : nil,
                    steps: guide.kind == .workout ? nil : guide.steps.count,
                    durationMinutes: guide.kind == .workout ? nil : guide.durationMinutes, space: guide.space)
            }
            return .json(GuidesResponse(guides: summaries))

        case ("GET", "guides/*"):
            let guide = try guideValue(id)
            let logs = db.logs.filter { $0.guideID == id }.sorted(by: Self.newestFirst).prefix(10)
            return .json(GuideResponse(guide: guide, logs: Array(logs)))

        case ("POST", "guides/*/logs"):
            let guide = try guideValue(id)
            let input = try request.decode(LogIn.self)
            try Self.validate(input)
            let log = try makeLog(input, id: db.nextHex(), guide: guide, loggedAt: clock.now, updatedAt: nil)
            db.logs.append(log)
            return .json(LogResponse(log: log), status: 201)

        case ("GET", "logs"):
            guard let to = request.value("to"), let toDay = LocalDay(to) else {
                throw .badRequest(detail: "to is required")
            }
            let fromText = request.value("from") ?? to
            guard let fromDay = LocalDay(fromText), let start = clock.date(local: fromText), let end = clock.date(local: to),
                start <= end, end.timeIntervalSince(start) <= 62 * 86_400 + 3600
            else { throw .badRequest(detail: "from and to are at most 62 days apart") }
            let inRange = db.logs.filter { $0.day >= fromDay && $0.day <= toDay }.sorted(by: Self.newestFirst)
            var weeks: [String: Int] = [:]
            var week = clock.weekStart(of: fromText)
            while week <= to {
                weeks[week] = 0
                week = clock.day(week, plus: 7)
            }
            for log in inRange { weeks[clock.weekStart(of: log.day.description), default: 0] += 1 }
            let latest = db.logs.sorted(by: Self.newestFirst).first
            return .json(
                LogsPeriod(
                    from: fromDay, to: toDay, logs: inRange,
                    weeks: weeks.keys.sorted().compactMap { key in
                        LocalDay(key).map { WeekCount(start: $0, sessions: weeks[key] ?? 0) }
                    },
                    latest: latest))

        case ("GET", "logs/*"):
            let log = try logValue(id)
            return .json(LogDetail(log: log, guide: db.guides.first { $0.id == log.guideID }))

        case ("PUT", "logs/*"):
            let index = try logIndex(id)
            let current = db.logs[index]
            let input = try request.decode(LogIn.self)
            try Self.validate(input)
            // As the hub: a guide deleted since leaves its logs their title.
            let guide = db.guides.first { $0.id == current.guideID }
                ?? Guide(id: current.guideID, kind: .workout, title: current.guideTitle)
            var log = try makeLog(
                input, id: current.id, guide: guide, loggedAt: current.loggedAt ?? clock.now, updatedAt: clock.now)
            log.source = current.source
            db.logs[index] = log
            return .json(LogResponse(log: log))

        case ("DELETE", "logs/*"):
            db.logs.remove(at: try logIndex(id))
            return .noContent

        case ("GET", "exercises/history"):
            guard let name = request.value("name"), !name.isEmpty else { throw .badRequest(detail: "name is required") }
            let guideID = request.value("guide_id")
            let limit = max(1, Int(request.value("limit") ?? "") ?? 20)
            var entries: [ExerciseHistory.Entry] = []
            for log in db.logs.sorted(by: Self.newestFirst) where guideID == nil || log.guideID == guideID {
                for exercise in log.circuits.flatMap({ $0.exercises }) where exercise.name == name {
                    entries.append(
                        ExerciseHistory.Entry(
                            logID: log.id, day: log.day, session: log.session, reps: exercise.reps,
                            load: exercise.load, done: exercise.done, efforts: exercise.efforts))
                }
            }
            return .json(ExerciseHistory(name: name, entries: Array(entries.prefix(limit))))

        default:
            throw .notFound
        }
    }

    func mealsRoute(_ request: MockRequest, parts: [String]) throws(APIError) -> MockResponse {
        let clock = db.clock
        let id = parts.first ?? ""
        switch (request.method, Self.shape(parts, words: ["estimate", "advice"])) {
        case ("GET", ""):
            let date = request.value("date") ?? clock.today
            guard date.count == 10, let day = LocalDay(date) else { throw .invalid(field: "date", detail: "date is YYYY-MM-DD") }
            // As the hub: one of the last 7 days without an advice that holds gets one now.
            let recent = (clock.day(clock.today, plus: -7)...clock.today).contains(date)
            if recent, db.advising[day] == nil, db.advice[day]?.fresh != true { db.adviseSoon(day) }
            return .json(mealDay(day))

        case ("POST", "advice"):
            let date = request.value("date") ?? ""
            guard date.count == 10, let day = LocalDay(date) else { throw .invalid(field: "date", detail: "date is YYYY-MM-DD") }
            guard db.meals.contains(where: { $0.date == day }) else {
                throw .server(status: 409, code: "no_meals", detail: "No meal is noted on that day.")
            }
            let started = db.adviseSoon(day)
            return .json(MealAdviceResponse(advice: db.advice[day], advising: started), status: 202)

        case ("POST", ""):
            var input = try request.decode(MealBody.self)
            let recipe = try mealRecipe(input.recipe)
            if let recipe, input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { input.text = recipe.title }
            try Self.validate(input, creating: true)
            let meal = Meal(
                id: db.nextHex(), date: input.day, time: input.time, moment: input.moment, text: input.text,
                photo: try storePhoto(input.photo) ?? "", createdAt: clock.now, recipe: recipe)
            db.meals.append(meal)
            db.estimating[meal.id] = Date()
            db.mealsChanged(on: meal.date)
            return .json(MealResponse(meal: meal), status: 201)

        case ("PUT", "*"):
            let index = try mealIndex(id)
            let input = try request.decode(MealBody.self)
            try Self.validate(input, creating: false)
            var meal = db.meals[index]
            let textChanged = meal.text != input.text
            meal.date = input.day
            meal.time = input.time
            meal.moment = input.moment
            meal.text = input.text
            switch input.photo {
            case .keep: break
            case .remove, .empty: meal.photo = ""
            case .set: meal.photo = try storePhoto(input.photo) ?? meal.photo
            }
            // As the hub: new words or a photo sent (`null` included) drop any estimate, a corrected one too.
            if textChanged || input.photo != .keep {
                meal.estimate = nil
                db.estimating[meal.id] = Date()
            }
            meal.updatedAt = clock.now
            let oldDay = db.meals[index].date
            db.meals[index] = meal
            db.mealsChanged(on: meal.date)
            if oldDay != meal.date { db.mealsChanged(on: oldDay) }
            return .json(MealResponse(meal: meal))

        case ("DELETE", "*"):
            let removed = db.meals.remove(at: try mealIndex(id))
            db.mealsChanged(on: removed.date)
            return .noContent

        case ("POST", "*/estimate"):
            let index = try mealIndex(id)
            db.meals[index].estimate = nil
            db.estimating[id] = Date()
            db.mealsChanged(on: db.meals[index].date)
            return .json(MealResponse(meal: db.meals[index], estimating: true), status: 202)

        case ("PUT", "*/estimate"):
            let index = try mealIndex(id)
            let correction = try request.decode(EstimateCorrection.self)
            guard (0...300).contains(correction.proteinG) else { throw .invalid(field: "protein_g", detail: "0 to 300") }
            guard (0...5000).contains(correction.kcal) else { throw .invalid(field: "kcal", detail: "0 to 5000") }
            db.estimating[id] = nil
            db.meals[index].estimate = MealEstimate(
                proteinG: correction.proteinG, kcal: correction.kcal, fatG: correction.fatG, carbsG: correction.carbsG,
                comment: correction.comment ?? "", at: clock.now, by: .user)
            db.mealsChanged(on: db.meals[index].date)
            return .json(MealResponse(meal: db.meals[index]))

        default:
            throw .notFound
        }
    }

    func imagesRoute(_ request: MockRequest, parts: [String]) throws(APIError) -> MockResponse {
        guard request.method == "GET", parts.count == 2 else { throw .notFound }
        let name = parts[1]
        let fixture = parts[0] == "images" ? try? Fixtures.image(name) : try? Fixtures.mealPhoto(name)
        guard let data = db.uploadedPhotos[name] ?? fixture else { throw .notFound }
        let type = name.hasSuffix(".png") ? "image/png" : "image/jpeg"
        return MockResponse(status: 200, body: data, contentType: type)
    }

    // MARK: Helpers

    static func newestFirst(_ a: WorkoutLog, _ b: WorkoutLog) -> Bool {
        (a.startedAt ?? .distantPast) > (b.startedAt ?? .distantPast)
    }

    func mealDay(_ date: LocalDay) -> MealsDay {
        let meals = db.meals.filter { $0.date == date }.sorted { $0.time < $1.time }
        func totals(_ meals: [Meal]) -> MealTotals {
            let estimates = meals.compactMap { $0.estimate }
            let protein = estimates.reduce(0) { $0 + $1.proteinG }
            let kcal = estimates.reduce(0) { $0 + $1.kcal }
            let fat = estimates.reduce(0) { $0 + ($1.fatG ?? 0) }
            let carbs = estimates.reduce(0) { $0 + ($1.carbsG ?? 0) }
            return MealTotals(
                proteinG: protein, kcal: kcal, fatG: fat, carbsG: carbs, meals: meals.count, estimated: estimates.count)
        }
        let earlier = db.meals.filter { $0.date <= date }
        let dayKeys = Set(earlier.map(\.date)).sorted(by: >).prefix(30)
        let days = dayKeys.map { day -> MealDaySummary in
            let summary = totals(db.meals.filter { $0.date == day })
            return MealDaySummary(
                date: day, proteinG: summary.proteinG, kcal: summary.kcal, fatG: summary.fatG,
                carbsG: summary.carbsG, meals: summary.meals, estimated: summary.estimated)
        }
        return MealsDay(
            date: date, meals: meals, totals: totals(meals),
            estimating: meals.map(\.id).filter { db.estimating[$0] != nil },
            advice: db.advice[date], advising: db.advising[date] != nil, targets: db.targets,
            moments: db.moments, days: Array(days))
    }

    private func storePhoto(_ change: MealBody.Photo) throws(APIError) -> String? {
        guard case .set(let dataURL) = change else { return nil }
        guard dataURL.hasPrefix("data:image/"), let comma = dataURL.firstIndex(of: ","),
            let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...]))
        else { throw .invalid(field: "photo", detail: "photo is a data URL") }
        guard data.count <= 9 * 1024 * 1024 else { throw .tooLarge }
        let name = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() + ".jpg"
        db.uploadedPhotos[name] = data
        return name
    }

    private func makeLog(_ input: LogIn, id: String, guide: Guide, loggedAt: Date, updatedAt: Date?) throws(APIError)
        -> WorkoutLog
    {
        let clock = db.clock
        let dayText = input.localDay ?? clock.day(of: input.startedAt)
        guard let day = LocalDay(dayText) else { throw .invalid(field: "local_day", detail: "local_day is YYYY-MM-DD") }
        return WorkoutLog(
            id: id, guideID: guide.id, guideTitle: guide.title, source: input.source, session: input.session,
            startedAt: input.startedAt, finishedAt: input.finishedAt,
            durationSeconds: input.durationSeconds.map { $0.rounded(.towardZero) },
            completed: input.completed, feeling: input.feeling, notes: input.notes, circuits: input.circuits,
            tz: input.tz, localDay: input.localDay, localTime: input.localTime, loggedAt: loggedAt,
            updatedAt: updatedAt, day: day, time: input.localTime ?? clock.time(of: input.startedAt), space: .perso)
    }

    func guideValue(_ id: String) throws(APIError) -> Guide {
        guard let guide = db.guides.first(where: { $0.id == id }) else { throw .notFound }
        return guide
    }

    private func logIndex(_ id: String) throws(APIError) -> Int {
        guard let index = db.logs.firstIndex(where: { $0.id == id }) else { throw .notFound }
        return index
    }

    private func logValue(_ id: String) throws(APIError) -> WorkoutLog { db.logs[try logIndex(id)] }

    private func mealIndex(_ id: String) throws(APIError) -> Int {
        guard let index = db.meals.firstIndex(where: { $0.id == id }) else { throw .notFound }
        return index
    }

    static func validate(_ log: LogIn) throws(APIError) {
        if log.notes.count > 2000 { throw .invalid(field: "notes", detail: "at most 2000 characters") }
        if let feeling = log.feeling, !(0...5).contains(feeling) { throw .invalid(field: "feeling", detail: "0 to 5") }
        if let finished = log.finishedAt, finished < log.startedAt {
            throw .invalid(field: "finished_at", detail: "before started_at")
        }
        for exercise in log.circuits.flatMap({ $0.exercises }) {
            for effort in exercise.efforts where effort.rpe.map({ !(1...10).contains($0) }) ?? false {
                throw .invalid(field: "rpe", detail: "1 to 10")
            }
        }
    }

    static func validate(_ meal: MealBody, creating: Bool) throws(APIError) {
        if meal.text.count > 1000 { throw .invalid(field: "text", detail: "at most 1000 characters") }
        if meal.time.wholeMatch(of: /\d{2}:\d{2}/) == nil { throw .invalid(field: "time", detail: "time is HH:MM") }
        if meal.moment == .unknown { throw .invalid(field: "moment", detail: "unknown moment") }
        if creating, meal.text.trimmingCharacters(in: .whitespaces).isEmpty {
            switch meal.photo {
            case .keep, .remove, .empty: throw .invalid(field: "text", detail: "a photo or a text is needed")
            case .set: break
            }
        }
    }
}

/// A meal as `POST /meals` and `PUT /meals/{id}` receive it. `MealIn` only encodes, and the
/// mock has to tell an absent `photo` (kept) from a `null` one (removed).
struct MealBody: Decodable {
    enum Photo: Hashable {
        case keep
        case remove
        case empty
        case set(String)
    }

    var date: String
    var time: String
    var moment: MealMoment
    var text: String
    var photo: Photo
    var recipe: RecipePortion?

    var day: LocalDay { LocalDay(date) ?? LocalDay(year: 1970, month: 1, day: 1) }

    enum CodingKeys: String, CodingKey {
        case date, time, moment, text, photo, recipe
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date)
        guard LocalDay(date) != nil else {
            throw DecodingError.dataCorruptedError(forKey: .date, in: c, debugDescription: "date is YYYY-MM-DD")
        }
        time = try c.decode(String.self, forKey: .time)
        moment = try c.decode(MealMoment.self, forKey: .moment)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        if !c.contains(.photo) {
            photo = .keep
        } else if let value = try c.decodeIfPresent(String.self, forKey: .photo) {
            photo = value.isEmpty ? .empty : .set(value)
        } else {
            photo = .remove
        }
        recipe = try c.decodeIfPresent(RecipePortion.self, forKey: .recipe)
    }
}
