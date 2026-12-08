import Foundation

/// Whether a link of the chat opens straight away or asks first (DESIGN §7.13). The same rules,
/// on the same cases, as the web app's `linkCheck.ts`: both are tested against
/// `web/lineup/src/features/chat/linkCheck.cases.json`.
///
/// The URL is read by hand, the way a browser reads it (a backslash ends the host too), so what
/// the warning names is the host that would really open, whatever Foundation makes of it.
public enum LinkCheck {
    public enum Action: String, Sendable, Equatable {
        /// A clean web link, an email address, a phone number.
        case open
        /// A `hub://` link: a screen of the app.
        case app
        /// Opens only after the warning.
        case ask
        /// Never opens (`javascript:`, `data:`, a file, a link without a scheme).
        case block
    }

    /// Why a link asks first, in the order the warning lists them.
    public enum Reason: String, Sendable, CaseIterable, Comparable {
        case scheme, userinfo, ip, homograph, shortener, mismatch, unfamiliar
        /// An in-app link that does something (it carries parameters), after a read.
        case deeplink

        public static func < (lhs: Reason, rhs: Reason) -> Bool {
            allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
        }
    }

    public struct Verdict: Sendable, Equatable {
        public var action: Action
        /// The host the link would really open, as written (lower case, no port).
        public var host: String?
        public var reasons: [Reason]
    }

    /// Link shorteners: where they lead is only known once opened.
    public static let shorteners: Set<String> = [
        "bit.ly", "bitly.com", "tinyurl.com", "t.co", "goo.gl", "ow.ly", "is.gd", "buff.ly", "rebrand.ly",
        "cutt.ly", "shorturl.at", "tiny.cc", "rb.gy", "t.ly", "s.id", "lnkd.in", "v.gd", "bl.ink", "short.io",
        "tiny.one", "shorte.st", "adf.ly", "x.co", "trib.al", "qrco.de",
    ]

    static let blockedSchemes: Set<String> = ["javascript", "data", "file", "vbscript", "blob"]

    /// - Parameters:
    ///   - text: what the link shows, when it is not the URL itself (`[text](url)`).
    ///   - read: what the request that wrote the message had read.
    ///   - known: the sites the user sent or opened in this thread (`userHosts(in:)`).
    public static func check(_ url: String, text: String? = nil, read: ChatRead, known: Set<String> = []) -> Verdict {
        guard let parsed = Parsed(url) else { return Verdict(action: .block, host: nil, reasons: [.scheme]) }
        switch parsed.scheme {
        case "mailto", "tel": return Verdict(action: .open, host: nil, reasons: [])
        case "hub":
            // Pairing never starts from a chat: only from a QR code or the system.
            let screen = parsed.host ?? ""
            if screen == "pair" { return Verdict(action: .block, host: nil, reasons: [.deeplink]) }
            if url.contains("?"), read != .none {
                return Verdict(action: .ask, host: "hub://\(screen)", reasons: [.deeplink])
            }
            return Verdict(action: .app, host: nil, reasons: [])
        case let scheme where blockedSchemes.contains(scheme): return Verdict(action: .block, host: nil, reasons: [.scheme])
        default: break
        }
        var reasons: [Reason] = []
        if parsed.scheme != "http" && parsed.scheme != "https" { reasons.append(.scheme) }
        guard let host = parsed.host, !host.isEmpty else {
            return Verdict(action: .block, host: nil, reasons: [.scheme])
        }
        if parsed.hasUserInfo { reasons.append(.userinfo) }
        if isAddress(host) { reasons.append(.ip) }
        if host.unicodeScalars.contains(where: { !$0.isASCII }) || host.contains("%")
            || host.split(separator: ".").contains(where: { $0.hasPrefix("xn--") })
        {
            reasons.append(.homograph)
        }
        let bare = normalized(host)
        if shorteners.contains(bare) { reasons.append(.shortener) }
        if let text, let shown = firstHost(in: text), !covers(shown, bare) { reasons.append(.mismatch) }
        if read != .none, !known.contains(where: { covers($0, bare) }) { reasons.append(.unfamiliar) }
        return Verdict(action: reasons.isEmpty ? .open : .ask, host: host, reasons: reasons.sorted())
    }

    /// The sites named in the user's own words: links, bare names, email addresses.
    public static func userHosts(in text: String) -> [String] {
        var hosts: [String] = []
        for token in tokens(text) {
            if let host = host(ofToken: token), !hosts.contains(host) { hosts.append(host) }
        }
        return hosts
    }

    /// `www.Example.org.` → `example.org`: the form sites are compared in.
    public static func normalized(_ host: String) -> String {
        var host = host.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// `host` is `site` or one of its subdomains.
    static func covers(_ site: String, _ host: String) -> Bool {
        let site = normalized(site)
        return host == site || host.hasSuffix("." + site)
    }

    static func isAddress(_ host: String) -> Bool {
        if host.hasPrefix("[") || host.contains(":") { return true }
        if host.allSatisfy(\.isASCIIDigit) { return true }
        if host.hasPrefix("0x"), host.dropFirst(2).allSatisfy(\.isHexDigit), host.count > 2 { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { !$0.isEmpty && $0.count <= 3 && $0.allSatisfy(\.isASCIIDigit) }
    }

    static func firstHost(in text: String) -> String? {
        tokens(text).lazy.compactMap(host(ofToken:)).first
    }

    private static let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "()<>[]{}\"'«»,;"))

    static func tokens(_ text: String) -> [String] {
        text.components(separatedBy: separators).filter { !$0.isEmpty }
    }

    /// The site a word names, or nil: `https://www.Example.net/a` → `example.net`,
    /// `jo@example.com` → `example.com`, `example.org.` → `example.org`.
    static func host(ofToken token: String) -> String? {
        var word = Substring(token)
        while let last = word.last, ".:!?".contains(last) { word.removeLast() }
        if let range = word.range(of: "://") { word = word[range.upperBound...] }
        if let end = word.firstIndex(where: { "/?#\\".contains($0) }) { word = word[..<end] }
        if let at = word.lastIndex(of: "@") { word = word[word.index(after: at)...] }
        if let colon = word.lastIndex(of: ":") { word = word[..<colon] }
        let host = word.lowercased()
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let tld = labels.last, (2...24).contains(tld.count),
            tld.allSatisfy({ $0.isASCII && $0.isLetter }),
            labels.dropLast().allSatisfy({ label in
                !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-"
                    && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            })
        else { return nil }
        return normalized(host)
    }

    /// A URL read like a browser reads it.
    struct Parsed {
        var scheme: String
        var host: String?
        var hasUserInfo = false

        init?(_ url: String) {
            let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let colon = url.firstIndex(of: ":") else { return nil }
            let scheme = url[..<colon].lowercased()
            guard let first = scheme.first, first.isASCII, first.isLetter,
                scheme.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+.-".contains($0)) })
            else { return nil }
            self.scheme = scheme
            var rest = url[url.index(after: colon)...]
            guard rest.hasPrefix("//") || rest.hasPrefix("\\\\") else { return }
            rest = rest.dropFirst(2)
            let authority = rest.prefix { !"/?#\\".contains($0) }
            var hostPort = Substring(authority)
            if let at = authority.lastIndex(of: "@") {
                hasUserInfo = true
                hostPort = authority[authority.index(after: at)...]
            }
            if hostPort.hasPrefix("["), let close = hostPort.firstIndex(of: "]") {
                host = String(hostPort[...close]).lowercased()
                return
            }
            if let portColon = hostPort.lastIndex(of: ":"),
                hostPort[hostPort.index(after: portColon)...].allSatisfy(\.isASCIIDigit)
            {
                hostPort = hostPort[..<portColon]
            }
            var name = hostPort.lowercased()
            while name.hasSuffix(".") { name.removeLast() }
            host = name
        }
    }
}

extension Character {
    fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}
