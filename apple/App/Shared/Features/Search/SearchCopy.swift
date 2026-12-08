import Foundation
import HubAPI
import HubCore
import HubDesign

/// The words of Recherche, the palette and the Mac menus (`Search.xcstrings`).
enum SearchCopy {
    /// A word by its key, which may be built at run time (`search.group.<name>`).
    static func string(_ key: String) -> String {
        String(localized: String.LocalizationValue(key), table: "Search", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    /// A phrase with arguments: `format("search.context.steps \(count)")` reads the key
    /// `search.context.steps %lld`.
    static func format(_ value: String.LocalizationValue) -> String {
        String(localized: value, table: "Search", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    /// The shared error copy for a failed call (DESIGN §10).
    static func errorCase(_ error: APIError, lastSync: Date? = nil) -> ErrorCase {
        switch error {
        case .unauthorized, .notPaired: .unauthorized
        case .notFound: .notFound
        case .runsByItself: .runsByItself
        case .hostUnreachable: .hostUnreachable
        case .hostRefused(let detail): .hostRefused(detail: detail)
        case .nameTaken: .nameTaken
        case .changedElsewhere: .changedElsewhere
        case .tooLarge: .tooLarge
        case .invalid(let field, let detail): .invalid(field: field, detail: detail)
        case .rateLimited: .rateLimited
        case .upstream: .upstream(dataFrom: lastSync)
        case .offline: .offline
        case .server, .timedOut: .server(lastSync: lastSync)
        default: error.isConnectivity ? .offline : .unknown
        }
    }

    static func errorMessage(_ error: APIError) -> String {
        ErrorCopy.message(for: errorCase(error))
    }
}
