/// The `code` of an error answer (docs/hub-api.md §1.1, and the codes the server adds:
/// `host_refused`, `name_taken`).
public enum ErrorCode: String, LenientEnum, CaseIterable {
    case badRequest = "bad_request"
    case unauthorized
    case forbidden
    case notFound = "not_found"
    case runsByItself = "runs_by_itself"
    case hostUnreachable = "host_unreachable"
    case hostRefused = "host_refused"
    /// A check's job asked for an Azure DevOps PR, or for a check that is not a GitHub Actions job.
    case notGithub = "not_github"
    case nameTaken = "name_taken"
    case gap
    case changedElsewhere = "changed_elsewhere"
    case tooLarge = "too_large"
    case invalid
    case rateLimited = "rate_limited"
    case upstream
    case disabled
    case unknown

    public static let unknownValue = ErrorCode.unknown
}

/// Every error answer: `{"detail", "code", "field"?}`, plus `current` on a `412` and
/// `expected_from_line` on a session `409 gap`. `detail` is English, for developers; the
/// app shows its own copy for `code`.
public struct ErrorBody: Codable, Hashable, Sendable, Error {
    public var detail: String
    public var code: ErrorCode
    public var field: String?
    /// The item as it is now, on `changed_elsewhere`; read it with `current(as:)`.
    public var current: JSONValue?
    public var expectedFromLine: Int?

    public init(
        detail: String, code: ErrorCode, field: String? = nil, current: JSONValue? = nil,
        expectedFromLine: Int? = nil
    ) {
        self.detail = detail
        self.code = code
        self.field = field
        self.current = current
        self.expectedFromLine = expectedFromLine
    }

    enum CodingKeys: String, CodingKey {
        case detail, code, field, current
        case expectedFromLine = "expected_from_line"
    }

    public func current<T: Decodable>(as type: T.Type) throws -> T? {
        guard let current, current != .null else { return nil }
        return try current.decode(as: type)
    }
}
