import Foundation

// Guides: workout programmes, recipes and step-by-step guides (docs/hub-api.md §9.1), in
// the guides web app's shapes.

public enum GuideKind: String, LenientEnum, CaseIterable {
    case workout
    case recipe
    case guide
    case unknown

    public static let unknownValue = GuideKind.unknown
}

/// What a list shows of a guide.
public struct GuideSummary: Codable, Hashable, Sendable, Identifiable, SpaceScoped {
    public var id: String
    public var kind: GuideKind
    public var title: String
    public var description: String
    public var updatedAt: Date?
    /// Workouts: the names of their sessions.
    public var sessions: [String]?
    /// Recipes and guides: how many steps.
    public var steps: Int?
    public var durationMinutes: Int?
    public var space: Space

    public init(
        id: String, kind: GuideKind, title: String, description: String = "", updatedAt: Date? = nil,
        sessions: [String]? = nil, steps: Int? = nil, durationMinutes: Int? = nil, space: Space = .perso
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.description = description
        self.updatedAt = updatedAt
        self.sessions = sessions
        self.steps = steps
        self.durationMinutes = durationMinutes
        self.space = space
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, title, description, sessions, steps, space
        case updatedAt = "updated_at"
        case durationMinutes = "duration_minutes"
    }
}

/// `GET /guides`
public struct GuidesResponse: Codable, Hashable, Sendable {
    public var guides: [GuideSummary]

    public init(guides: [GuideSummary] = []) {
        self.guides = guides
    }
}

public struct Exercise: Codable, Hashable, Sendable {
    public var name: String
    /// Free text: `12`, `10 par bras`; empty for a timed one.
    public var reps: String
    /// Seconds, 0 for a counted one.
    public var duration: Int
    public var load: String
    public var instructions: String
    /// `images/<sha256>.<ext>`, fetched from `GET /images/<name>`; empty for none.
    public var image: String
    /// Seconds of rest after it, overriding the circuit's.
    public var rest: Int?

    public init(
        name: String, reps: String = "", duration: Int = 0, load: String = "", instructions: String = "",
        image: String = "", rest: Int? = nil
    ) {
        self.name = name
        self.reps = reps
        self.duration = duration
        self.load = load
        self.instructions = instructions
        self.image = image
        self.rest = rest
    }

    enum CodingKeys: String, CodingKey {
        case name, reps, duration, load, instructions, image, rest
    }

    public var isTimed: Bool { duration > 0 }
    /// The image's name for `GET /images/<name>`.
    public var imageName: String? { Guide.imageName(image) }
}

// The ported workout logic also reads guide sessions under a converting key strategy, so
// these three types accept both spellings of each key (`WireKey`).
extension Exercise {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: WireKey.self)
        guard let name = try c.value(String.self, "name") else {
            throw DecodingError.keyNotFound(
                WireKey("name"), .init(codingPath: c.codingPath, debugDescription: "An exercise has a name."))
        }
        self.init(
            name: name,
            reps: try c.text("reps") ?? "",
            duration: try c.value(Int.self, "duration") ?? 0,
            load: try c.text("load") ?? "",
            instructions: try c.text("instructions") ?? "",
            image: try c.text("image") ?? "",
            rest: try c.value(Int.self, "rest")
        )
    }
}

public struct Circuit: Codable, Hashable, Sendable {
    public var name: String
    public var rounds: Int
    public var restBetweenExercises: Int
    public var restBetweenRounds: Int
    public var restAfter: Int
    public var notes: String
    public var exercises: [Exercise]

    public init(
        name: String = "", rounds: Int = 1, restBetweenExercises: Int = 0, restBetweenRounds: Int = 0,
        restAfter: Int = 0, notes: String = "", exercises: [Exercise] = []
    ) {
        self.name = name
        self.rounds = max(1, rounds)
        self.restBetweenExercises = restBetweenExercises
        self.restBetweenRounds = restBetweenRounds
        self.restAfter = restAfter
        self.notes = notes
        self.exercises = exercises
    }

    enum CodingKeys: String, CodingKey {
        case name, rounds, notes, exercises
        case restBetweenExercises = "rest_between_exercises"
        case restBetweenRounds = "rest_between_rounds"
        case restAfter = "rest_after"
    }
}

extension Circuit {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: WireKey.self)
        self.init(
            name: try c.text("name") ?? "",
            rounds: try c.value(Int.self, "rounds") ?? 1,
            restBetweenExercises: try c.value(Int.self, "rest_between_exercises") ?? 0,
            restBetweenRounds: try c.value(Int.self, "rest_between_rounds") ?? 0,
            restAfter: try c.value(Int.self, "rest_after") ?? 0,
            notes: try c.text("notes") ?? "",
            exercises: try c.value([Exercise].self, "exercises") ?? []
        )
    }
}

/// A session of a workout programme ("Séance A").
public struct WorkoutSession: Codable, Hashable, Sendable {
    public var name: String
    public var notes: String
    public var circuits: [Circuit]

    public init(name: String, notes: String = "", circuits: [Circuit] = []) {
        self.name = name
        self.notes = notes
        self.circuits = circuits
    }

    enum CodingKeys: String, CodingKey {
        case name, notes, circuits
    }
}

extension WorkoutSession {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: WireKey.self)
        guard let name = try c.value(String.self, "name") else {
            throw DecodingError.keyNotFound(
                WireKey("name"), .init(codingPath: c.codingPath, debugDescription: "A session has a name."))
        }
        self.init(name: name, notes: try c.text("notes") ?? "", circuits: try c.value([Circuit].self, "circuits") ?? [])
    }
}

public struct Ingredient: Codable, Hashable, Sendable {
    public var name: String
    public var quantity: String
    /// The ingredient list's sub-heading; empty for none.
    public var group: String

    public init(name: String, quantity: String = "", group: String = "") {
        self.name = name
        self.quantity = quantity
        self.group = group
    }

    enum CodingKeys: String, CodingKey {
        case name, quantity, group
    }
}

extension Ingredient {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        quantity = try c.text(.quantity)
        group = try c.text(.group)
    }
}

public struct GuideStep: Codable, Hashable, Sendable {
    public var title: String
    public var text: String
    /// Seconds, 0 for none.
    public var timer: Int
    public var timerLabel: String
    public var image: String

    public init(title: String = "", text: String, timer: Int = 0, timerLabel: String = "", image: String = "") {
        self.title = title
        self.text = text
        self.timer = timer
        self.timerLabel = timerLabel
        self.image = image
    }

    enum CodingKeys: String, CodingKey {
        case title, text, timer, image
        case timerLabel = "timer_label"
    }

    public var hasTimer: Bool { timer > 0 }
    public var imageName: String? { Guide.imageName(image) }
}

extension GuideStep {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.text(.title)
        text = try c.text(.text)
        timer = try c.decodeIfPresent(Int.self, forKey: .timer) ?? 0
        timerLabel = try c.text(.timerLabel)
        image = try c.text(.image)
    }
}

/// A whole guide. Workouts fill `equipment` and `sessions`; recipes and guides fill
/// `servings`, `durationMinutes`, `ingredients` and `steps`.
public struct Guide: Codable, Hashable, Sendable, Identifiable, SpaceScoped {
    public var id: String
    public var kind: GuideKind
    public var title: String
    public var description: String
    public var createdAt: Date?
    public var updatedAt: Date?
    public var space: Space
    public var equipment: String
    public var sessions: [WorkoutSession]
    public var servings: String
    public var durationMinutes: Int
    public var ingredients: [Ingredient]
    public var steps: [GuideStep]
    /// The version `PUT` and `DELETE /guides/{id}` name in `If-Match`: a hash of what the
    /// guide holds. Only on one guide read whole.
    public var rev: String?

    public init(
        id: String, kind: GuideKind, title: String, description: String = "", createdAt: Date? = nil,
        updatedAt: Date? = nil, space: Space = .perso, equipment: String = "", sessions: [WorkoutSession] = [],
        servings: String = "", durationMinutes: Int = 0, ingredients: [Ingredient] = [], steps: [GuideStep] = [],
        rev: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.description = description
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.space = space
        self.equipment = equipment
        self.sessions = sessions
        self.servings = servings
        self.durationMinutes = durationMinutes
        self.ingredients = ingredients
        self.steps = steps
        self.rev = rev
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, title, description, space, equipment, sessions, servings, ingredients, steps, rev
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case durationMinutes = "duration_minutes"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(title, forKey: .title)
        try c.encode(description, forKey: .description)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try c.encode(space, forKey: .space)
        if kind == .workout {
            try c.encode(equipment, forKey: .equipment)
            try c.encode(sessions, forKey: .sessions)
        } else {
            try c.encode(servings, forKey: .servings)
            try c.encode(durationMinutes, forKey: .durationMinutes)
            try c.encode(ingredients, forKey: .ingredients)
            try c.encode(steps, forKey: .steps)
        }
        try c.encodeIfPresent(rev, forKey: .rev)
    }

    /// The kinds the app edits (a workout's sessions are the assistant's): `PUT /guides/{id}`.
    public var isEditable: Bool { kind == .recipe || kind == .guide }

    public func session(named name: String) -> WorkoutSession? {
        sessions.first { $0.name == name }
    }

    /// `images/<sha256>.png` → `<sha256>.png`, the name `GET /images/<name>` takes.
    static func imageName(_ path: String) -> String? {
        guard !path.isEmpty else { return nil }
        return path.hasPrefix("images/") ? String(path.dropFirst("images/".count)) : path
    }
}

extension Guide {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(GuideKind.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        description = try c.text(.description)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        space = try c.decodeIfPresent(Space.self, forKey: .space) ?? .perso
        equipment = try c.text(.equipment)
        sessions = try c.list([WorkoutSession].self, .sessions)
        servings = try c.text(.servings)
        durationMinutes = try c.decodeIfPresent(Int.self, forKey: .durationMinutes) ?? 0
        ingredients = try c.list([Ingredient].self, .ingredients)
        steps = try c.list([GuideStep].self, .steps)
        rev = try c.decodeIfPresent(String.self, forKey: .rev)
    }
}

/// `PUT /guides/{id}`: a recipe (or a step-by-step guide) whole, as its editor leaves it.
public struct RecipeEdit: Codable, Hashable, Sendable {
    public var title: String
    public var description: String
    /// Free text: "4 personnes", "6 boîtes".
    public var servings: String
    public var durationMinutes: Int
    public var ingredients: [Ingredient]
    public var steps: [GuideStep]

    public init(
        title: String, description: String = "", servings: String = "", durationMinutes: Int = 0,
        ingredients: [Ingredient] = [], steps: [GuideStep] = []
    ) {
        self.title = title
        self.description = description
        self.servings = servings
        self.durationMinutes = durationMinutes
        self.ingredients = ingredients
        self.steps = steps
    }

    public init(_ guide: Guide) {
        self.init(
            title: guide.title, description: guide.description, servings: guide.servings,
            durationMinutes: guide.durationMinutes, ingredients: guide.ingredients, steps: guide.steps)
    }

    enum CodingKeys: String, CodingKey {
        case title, description, servings, ingredients, steps
        case durationMinutes = "duration_minutes"
    }
}

/// `PUT /guides/{id}`, `POST /guides/{id}/restore`: the guide as kept, with its new `rev`.
public struct GuideSaved: Codable, Hashable, Sendable {
    public var guide: Guide

    public init(guide: Guide) {
        self.guide = guide
    }
}

/// `GET /guides/{id}`: the guide with its last ten logs.
public struct GuideResponse: Codable, Hashable, Sendable {
    public var guide: Guide
    public var logs: [WorkoutLog]

    public init(guide: Guide, logs: [WorkoutLog] = []) {
        self.guide = guide
        self.logs = logs
    }
}
