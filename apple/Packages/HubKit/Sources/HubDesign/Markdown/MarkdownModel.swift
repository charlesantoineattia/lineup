import Foundation
import Markdown
import SwiftUI

/// Markdown parsed into blocks of native text (ARCHITECTURE §1: swift-markdown, no web view).
public struct MarkdownDocument: Sendable, Equatable {
    public indirect enum Block: Sendable, Equatable {
        case heading(level: Int, text: AttributedString)
        case paragraph(AttributedString)
        case list(ordered: Bool, start: Int, items: [ListItem])
        case quote([Block])
        case code(language: String?, code: String)
        case table(header: [AttributedString], rows: [[AttributedString]])
        case rule
    }

    public struct ListItem: Sendable, Equatable {
        /// `nil` for a plain item, `true` or `false` for a task list item.
        public var checked: Bool?
        public var blocks: [Block]
    }

    /// How links of the text behave.
    public enum LinkPolicy: Sendable {
        /// Web links are live, and in-app links that only open a screen (`inAppRoutes`).
        case enabled
        /// Third-party text (a PR comment, a transcript, a note from elsewhere): no link is
        /// live, in-app ones included. Wiki links resolved by the app stay live.
        case disabled
    }

    /// The `hub://` hosts a link inside a text may open: screens to read, nothing that pairs,
    /// starts a workout or opens a form. Everything else stays plain text.
    public static let inAppRoutes: Set<String> = ["pr", "run", "issue", "reminder", "handoff", "session", "guide", "note", "timers"]

    static func isLive(_ url: URL, links: LinkPolicy) -> Bool {
        guard links == .enabled, let scheme = url.scheme?.lowercased() else { return false }
        switch scheme {
        case "http", "https", "mailto": return true
        case "hub": return url.host().map { inAppRoutes.contains($0.lowercased()) } ?? false
        default: return false
        }
    }

    /// Turns `[[name]]` into the in-app URL of that fiche, or nil when it does not exist.
    public typealias WikiResolver = @Sendable (String) -> URL?

    public var blocks: [Block]

    public init(_ source: String, links: LinkPolicy = .enabled, wikiLinks: WikiResolver? = nil) {
        let prepared = wikiLinks == nil ? source : Self.rewriteWikiLinks(source)
        let document = Document(parsing: prepared, options: [.disableSmartOpts])
        let converter = Converter(links: links, wikiLinks: wikiLinks)
        blocks = document.children.compactMap { converter.block($0) }
    }

    /// The words only, for a one-line excerpt (a reply's quote): no stars, backticks or heading
    /// marks; blocks run together with a space.
    public var plainText: String {
        Self.plain(blocks).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func plain(_ blocks: [Block]) -> String {
        blocks.map { block -> String in
            switch block {
            case .heading(_, let text), .paragraph(let text): String(text.characters)
            case .list(_, _, let items): items.map { plain($0.blocks) }.joined(separator: " ")
            case .quote(let inner): plain(inner)
            case .code(_, let code): code
            case .table(let header, let rows):
                ([header] + rows).map { $0.map { String($0.characters) }.joined(separator: " ") }.joined(separator: " ")
            case .rule: ""
            }
        }.joined(separator: " ")
    }

    static let wikiScheme = "hub-wiki"

    /// `[[name|alias]]` becomes `[alias](hub-wiki:name)` outside fenced code, so the parser sees
    /// one link instead of loose brackets.
    static func rewriteWikiLinks(_ source: String) -> String {
        let pattern = /\[\[([^\[\]|]+)(?:\|([^\[\]]+))?\]\]/
        var inFence = false
        return source.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inFence.toggle()
                return String(line)
            }
            guard !inFence else { return String(line) }
            return String(line).replacing(pattern) { match in
                let name = String(match.output.1).trimmingCharacters(in: .whitespaces)
                let label = match.output.2.map { String($0).trimmingCharacters(in: .whitespaces) } ?? name
                let encoded = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_."))) ?? name
                return "[\(label)](\(wikiScheme):\(encoded))"
            }
        }.joined(separator: "\n")
    }
}

/// The attribute that marks a wiki link to a missing fiche, drawn secondary with a dotted underline.
public enum MissingNoteAttribute: AttributedStringKey {
    public typealias Value = Bool
    public static let name = "hub.missingNote"
}

private struct Converter {
    let links: MarkdownDocument.LinkPolicy
    let wikiLinks: MarkdownDocument.WikiResolver?

    func block(_ markup: Markup) -> MarkdownDocument.Block? {
        switch markup {
        case let heading as Heading:
            return .heading(level: heading.level, text: inlines(heading.children))
        case let paragraph as Paragraph:
            return .paragraph(inlines(paragraph.children))
        case let list as UnorderedList:
            return .list(ordered: false, start: 1, items: list.listItems.map { item($0) })
        case let list as OrderedList:
            return .list(ordered: true, start: Int(list.startIndex), items: list.listItems.map { item($0) })
        case let quote as BlockQuote:
            return .quote(quote.children.compactMap { block($0) })
        case let code as Markdown.CodeBlock:
            var text = code.code
            if text.hasSuffix("\n") { text.removeLast() }
            return .code(language: code.language.flatMap { $0.isEmpty ? nil : $0 }, code: text)
        case is ThematicBreak:
            return .rule
        case let table as Markdown.Table:
            let header = table.head.cells.map { inlines($0.children) }
            let rows = table.body.rows.map { row in Array(row.cells.map { inlines($0.children) }) }
            return .table(header: Array(header), rows: Array(rows))
        case let html as HTMLBlock:
            return .paragraph(AttributedString(html.rawHTML.trimmingCharacters(in: .newlines)))
        default:
            let text = markup.format().trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : .paragraph(AttributedString(text))
        }
    }

    func item(_ item: ListItem) -> MarkdownDocument.ListItem {
        let checked: Bool? = switch item.checkbox {
        case .checked: true
        case .unchecked: false
        case nil: nil
        }
        return MarkdownDocument.ListItem(checked: checked, blocks: item.children.compactMap { block($0) })
    }

    func inlines(_ children: some Sequence<Markup>, intent: InlinePresentationIntent = []) -> AttributedString {
        var result = AttributedString()
        for child in children {
            result += inline(child, intent: intent)
        }
        return result
    }

    func inline(_ markup: Markup, intent: InlinePresentationIntent) -> AttributedString {
        switch markup {
        case let text as Markdown.Text:
            return styled(text.string, intent)
        case let emphasis as Emphasis:
            return inlines(emphasis.children, intent: intent.union(.emphasized))
        case let strong as Strong:
            return inlines(strong.children, intent: intent.union(.stronglyEmphasized))
        case let strike as Strikethrough:
            return inlines(strike.children, intent: intent.union(.strikethrough))
        case let code as InlineCode:
            return styled(code.code, intent.union(.code))
        case is SoftBreak:
            return styled(" ", intent)
        case is LineBreak:
            return styled("\n", intent)
        case let link as Markdown.Link:
            return linked(link, intent: intent)
        case let image as Markdown.Image:
            let alt = image.plainText
            return styled(alt.isEmpty ? (image.source ?? "") : alt, intent.union(.emphasized))
        case let html as InlineHTML:
            return styled(html.rawHTML, intent)
        default:
            return styled(markup.format(), intent)
        }
    }

    func linked(_ link: Markdown.Link, intent: InlinePresentationIntent) -> AttributedString {
        var text = inlines(link.children, intent: intent)
        guard let destination = link.destination, let url = URL(string: destination) else { return text }
        if url.scheme == MarkdownDocument.wikiScheme {
            let name = (url.absoluteString.dropFirst(MarkdownDocument.wikiScheme.count + 1)).removingPercentEncoding ?? ""
            if let target = wikiLinks?(name) {
                text.link = target
            } else {
                text[MissingNoteAttribute.self] = true
                text.foregroundColor = .secondary
                text.underlineStyle = Text.LineStyle(pattern: .dot)
            }
            return text
        }
        if MarkdownDocument.isLive(url, links: links) { text.link = url }
        return text
    }

    func styled(_ string: String, _ intent: InlinePresentationIntent) -> AttributedString {
        var text = AttributedString(string)
        if !intent.isEmpty { text.inlinePresentationIntent = intent }
        return text
    }
}
