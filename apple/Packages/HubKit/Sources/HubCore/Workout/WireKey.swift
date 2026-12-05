import Foundation

/// A key spelled the way the API spells it, snake_case.
///
/// Encoding under this key writes the snake_case name with either key strategy, since
/// `.convertToSnakeCase` leaves a lower-case name unchanged. Decoding tries the snake_case
/// name, then the camelCase one `.convertFromSnakeCase` turns it into, so these types read
/// the same with a plain decoder and with a converting one.
struct WireKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(_ name: String) { stringValue = name }
    init?(stringValue: String) { self.init(stringValue) }
    init?(intValue: Int) { nil }

    static func spellings(of name: String) -> [WireKey] {
        let parts = name.split(separator: "_")
        guard parts.count > 1 else { return [WireKey(name)] }
        let camel = String(parts[0]) + parts.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        return [WireKey(name), WireKey(camel)]
    }
}

extension KeyedDecodingContainer where Key == WireKey {
    /// nil when the key is absent or null; a value of the wrong type still throws.
    func value<T: Decodable>(_ type: T.Type, _ name: String) throws -> T? {
        for key in WireKey.spellings(of: name) where contains(key) {
            if let value = try decodeIfPresent(T.self, forKey: key) { return value }
        }
        return nil
    }

    /// Text that may come as a number (`"reps": 15`).
    func text(_ name: String) throws -> String? {
        for key in WireKey.spellings(of: name) where contains(key) {
            if let number = try? decodeIfPresent(Int.self, forKey: key) { return String(number) }
            if let text = try decodeIfPresent(String.self, forKey: key) { return text }
        }
        return nil
    }
}

extension KeyedEncodingContainer where Key == WireKey {
    mutating func put<T: Encodable>(_ value: T, _ name: String) throws {
        try encode(value, forKey: WireKey(name))
    }
}
