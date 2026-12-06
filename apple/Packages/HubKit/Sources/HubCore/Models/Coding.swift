import Foundation

/// The JSON conventions of the Hub API (docs/hub-api.md §1): snake_case keys spelled out in
/// each model's `CodingKeys`, instants in ISO 8601 UTC with a `Z`.
public enum HubJSON {
    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = Instant.parse(text) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "Not an ISO 8601 instant: \(text)")
            }
            return date
        }
        return decoder
    }

    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Instant.format(date))
        }
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try decoder().decode(type, from: data)
    }

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        try encoder().encode(value)
    }
}

/// Instants as the API writes them: `2026-11-26T14:32:05Z`, read leniently (fractional
/// seconds, an offset, or no seconds, as pr-watch records sometimes hold).
public enum Instant {
    private static let plain = Date.ISO8601FormatStyle()
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    public static func parse(_ text: String) -> Date? {
        if let date = try? plain.parse(text) { return date }
        if let date = try? fractional.parse(text) { return date }
        if let padded = withSeconds(text) {
            return try? plain.parse(padded)
        }
        return nil
    }

    public static func format(_ date: Date) -> String {
        plain.format(date)
    }

    /// `2026-11-26T09:25Z` → `2026-11-26T09:25:00Z`.
    private static func withSeconds(_ text: String) -> String? {
        guard let t = text.firstIndex(of: "T") else { return nil }
        let clock = text[text.index(after: t)...]
        guard clock.count >= 5 else { return nil }
        let minutesEnd = clock.index(clock.startIndex, offsetBy: 5)
        let rest = clock[minutesEnd...]
        guard rest.first.map({ $0 == "Z" || $0 == "+" || $0 == "-" }) == true else { return nil }
        return String(text[...t]) + clock[..<minutesEnd] + ":00" + rest
    }
}

/// An enum read from the API that never fails on a value added later: an unknown raw value
/// becomes `unknownValue`, so a new server never breaks an older app's snapshot. That is an
/// `unknown` case, which the presentation gives its own fallback, except for `Space` (shown
/// as Perso, the server's rule 6), `Scope` (Tout) and `Tone` (quiet).
public protocol LenientEnum: RawRepresentable, Codable, Hashable, Sendable where RawValue == String {
    static var unknownValue: Self { get }
}

extension LenientEnum {
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? Self.unknownValue
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Any JSON value, for the parts of a body whose shape depends on the route (the `current`
/// item of a `412`).
public enum JSONValue: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// The value read again as a model, with the API's conventions.
    public func decode<T: Decodable>(as type: T.Type) throws -> T {
        try HubJSON.decode(type, from: try JSONEncoder().encode(self))
    }
}

extension KeyedDecodingContainer {
    /// A list the server may leave out (older records): empty when absent or null.
    func list<T: Decodable>(_ type: [T].Type, _ key: Key) throws -> [T] {
        try decodeIfPresent(type, forKey: key) ?? []
    }

    /// A string the server may leave out or null: empty when absent. Older records hold
    /// some of them as numbers (`"reps": 15`).
    func text(_ key: Key) throws -> String {
        if let number = try? decodeIfPresent(Int.self, forKey: key) { return String(number) }
        return try decodeIfPresent(String.self, forKey: key) ?? ""
    }
}
