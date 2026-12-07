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

    /// The shared link host's form (docs/hub.md, "Universal links"):
    /// `https://<host>/h/<hub host>/<kind>/<rest>?<query>` stands for
    /// `https://<hub host>/lineup/<kind>/<rest>?<query>`, for the published app that cannot be
    /// associated with each hub's own domain.
    public static let sharedPrefix = "/h"

    /// The `hub://` link of a shared link, or `nil` unless `<hub host>` is the hub this app is
    /// paired with; the rest is read exactly as `hubURL(for:host:)` reads the hub's own link,
    /// so a shared link never pairs either.
    public static func hubURL(forShared url: URL, host: String, pairedHost: String) -> URL? {
        let host = host.trimmingCharacters(in: .whitespaces).lowercased()
        guard !host.isEmpty, let paired = hostname(of: pairedHost), paired != host,
            url.scheme?.lowercased() == "https", url.host()?.lowercased() == host,
            url.port == nil || url.port == 443, url.user() == nil, url.password() == nil,
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }

        let path = components.percentEncodedPath
        guard path.hasPrefix(sharedPrefix + "/") else { return nil }
        let tail = path.dropFirst(sharedPrefix.count + 1)
        let hub = tail.prefix { $0 != "/" }
        guard hub.lowercased() == paired else { return nil }
        var own = "https://\(paired)\(pathPrefix)\(tail.dropFirst(hub.count))"
        if let query = components.percentEncodedQuery, !query.isEmpty { own += "?\(query)" }
        guard let ownURL = URL(string: own) else { return nil }
        return hubURL(for: ownURL, host: paired)
    }

    /// The host name of a pairing's host (`hub.example.com`, `hub.example.com:8443` or an
    /// address with a scheme), lower-cased.
    static func hostname(of pairing: String) -> String? {
        let text = pairing.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = URL(string: text.contains("://") ? text : "https://\(text)")
        guard let host = url?.host()?.lowercased(), !host.isEmpty else { return nil }
        return host
    }
}
