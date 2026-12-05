import Foundation

/// The `https://<host>/lineup/<kind>/<rest>?<query>` links the assistant sends: the same path as
/// `hub://<kind>/<rest>?<query>` (DESIGN §3.6), opened by this app where it is installed and by
/// the web app elsewhere. `/lineup` itself is `hub://today`.
///
/// Only the host the app is associated with (`LINEUP_LINK_HOST`) counts, over https, with no
/// port, user or password. A pairing link has no universal form: `/lineup/pair` is the web
/// app's own page, refused here so a link from outside can never change the server the app
/// trusts.
public enum UniversalLink {
    public static let pathPrefix = "/lineup"

    /// The `hub://` link a universal link stands for, or `nil` for another host, another path
    /// or a pairing link.
    public static func hubURL(for url: URL, host: String) -> URL? {
        let host = host.trimmingCharacters(in: .whitespaces).lowercased()
        guard !host.isEmpty, url.scheme?.lowercased() == "https", url.host()?.lowercased() == host,
            url.port == nil || url.port == 443, url.user() == nil, url.password() == nil,
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }

        let path = components.percentEncodedPath
        guard path == pathPrefix || path.hasPrefix(pathPrefix + "/") else { return nil }
        let rest = path.dropFirst(pathPrefix.count).drop { $0 == "/" }
        if rest.isEmpty { return URL(string: "hub://today") }

        let kind = rest.prefix { $0 != "/" }
        guard kind.allSatisfy({ $0.isASCII && $0.isLetter }), kind.lowercased() != "pair" else { return nil }
        var link = "hub://\(rest)"
        if let query = components.percentEncodedQuery, !query.isEmpty { link += "?\(query)" }
        return URL(string: link)
    }
}
