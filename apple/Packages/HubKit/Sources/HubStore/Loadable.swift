import Foundation
import HubAPI

/// What a store publishes for one resource (ARCHITECTURE §4): nothing yet, the cached snapshot,
/// the server's answer, or a failure that keeps the last value on screen.
public enum Loadable<Value: Sendable>: Sendable {
    case empty
    case cached(Value, at: Date)
    case fresh(Value, at: Date)
    case failed(APIError, lastValue: Value?)

    public var value: Value? {
        switch self {
        case .empty: nil
        case .cached(let value, _), .fresh(let value, _): value
        case .failed(_, let value): value
        }
    }

    public var error: APIError? {
        if case .failed(let error, _) = self { return error }
        return nil
    }

    /// When the shown value was fetched; `nil` for a failure, which keeps no date of its own.
    public var fetchedAt: Date? {
        switch self {
        case .cached(_, let at), .fresh(_, let at): at
        case .empty, .failed: nil
        }
    }

    public var isFresh: Bool {
        if case .fresh = self { return true }
        return false
    }

    public func map<Other: Sendable>(_ transform: (Value) -> Other) -> Loadable<Other> {
        switch self {
        case .empty: .empty
        case .cached(let value, let at): .cached(transform(value), at: at)
        case .fresh(let value, let at): .fresh(transform(value), at: at)
        case .failed(let error, let value): .failed(error, lastValue: value.map(transform))
        }
    }
}

extension Loadable: Equatable where Value: Equatable {}
