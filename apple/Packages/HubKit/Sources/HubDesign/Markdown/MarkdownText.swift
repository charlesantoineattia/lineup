import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Markdown rendered natively: handoff bodies, PR descriptions, replies, fiches (DESIGN §6.6,
/// §6.7, §7.12). Text is selectable; code blocks scroll sideways and copy; third-party text
/// gets `links: .disabled`.
public struct MarkdownText: View {
    let document: MarkdownDocument

    /// Parses `source` each time the view is created: fine for a handoff or a PR body. A long
    /// transcript parses once in its model and uses `init(document:)`.
    public init(_ source: String, links: MarkdownDocument.LinkPolicy = .enabled, wikiLinks: MarkdownDocument.WikiResolver? = nil) {
        document = MarkdownDocument(source, links: links, wikiLinks: wikiLinks)
    }

    public init(document: MarkdownDocument) {
        self.document = document
    }

    public var body: some View {
        MarkdownBlocks(blocks: document.blocks, depth: 0)
            .textSelection(.enabled)
            .tint(Color.hub.tint)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MarkdownBlocks: View {
    let blocks: [MarkdownDocument.Block]
    let depth: Int

    var body: some View {
        VStack(alignment: .leading, spacing: depth == 0 ? Spacing.m : Spacing.s) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                MarkdownBlockView(block: block, depth: depth)
                    .padding(.top, topPadding(block, index: index))
            }
        }
    }

    private func topPadding(_ block: MarkdownDocument.Block, index: Int) -> CGFloat {
        guard index > 0, case .heading(let level, _) = block else { return 0 }
        return level <= 2 ? Spacing.m : Spacing.xs
    }
}

struct MarkdownBlockView: View {
    let block: MarkdownDocument.Block
    let depth: Int

    var body: some View {
        switch block {
        case .heading(let level, let text):
            Text(text)
                .font(headingFont(level))
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph(let text):
            Text(text)
                .font(.hub.body)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .modifier(MissingNoteHint(text: text))
        case .list(let ordered, let start, let items):
            VStack(alignment: .leading, spacing: Spacing.xs + 2) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                        marker(ordered: ordered, number: start + index, item: item)
                        MarkdownBlocks(blocks: item.blocks, depth: depth + 1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        case .quote(let blocks):
            HStack(alignment: .top, spacing: Spacing.m) {
                Capsule()
                    .fill(Color.hub.tint.opacity(0.35))
                    .frame(width: 3)
                MarkdownBlocks(blocks: blocks, depth: depth + 1)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .code(let language, let code):
            CodeBlock(language: language, code: code)
        case .table(let header, let rows):
            MarkdownTable(header: header, rows: rows)
        case .rule:
            Divider().padding(.vertical, Spacing.xs)
        }
    }

    @ViewBuilder
    private func marker(ordered: Bool, number: Int, item: MarkdownDocument.ListItem) -> some View {
        if let checked = item.checked {
            Image(systemName: checked ? ItemStatus.ready.symbol : "circle")
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(checked ? Color.hub.statusOk : .secondary)
                .accessibilityLabel(checked ? CommonCopy.done : "")
        } else if ordered {
            Text(verbatim: "\(number).")
                .font(.hub.body.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 18, alignment: .trailing)
        } else {
            Text(verbatim: depth == 0 ? "•" : "◦")
                .font(.hub.body.weight(.bold))
                .foregroundStyle(Color.hub.tint)
                .frame(minWidth: 12)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .system(.title2, weight: .bold)
        case 2: .hub.sectionTitle
        case 3: .hub.cardTitle
        default: .system(.subheadline, weight: .semibold)
        }
    }
}

/// SF Mono on a tertiary fill, scrolling sideways, with a copy button (DESIGN §6.7).
struct CodeBlock: View {
    let language: String?
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if let language {
                    Text(verbatim: language)
                        .font(.hub.ref(.caption, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Pasteboard.copy(code)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    Label(copied ? CommonCopy.copied : CommonCopy.string("markdown.copy_code"), systemImage: copied ? "checkmark" : "doc.on.doc")
                        .labelStyle(.iconOnly)
                        .font(.footnote.weight(.semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(minWidth: 32, minHeight: 28)
                        .hubTouchTarget()
                }
                .buttonStyle(.plain)
                .foregroundStyle(copied ? Color.hub.statusOk : .secondary)
            }
            .padding(.leading, Spacing.m)
            .padding(.trailing, Spacing.xxs)
            ScrollView(.horizontal) {
                Text(verbatim: code)
                    .font(.hub.ref(.footnote))
                    .lineSpacing(3)
                    .fixedSize(horizontal: true, vertical: true)
                    .padding(.horizontal, Spacing.m)
                    .padding(.bottom, Spacing.m)
                    .padding(.top, language == nil ? 0 : Spacing.xxs)
            }
            .scrollIndicators(.hidden)
        }
        .background(.fill.tertiary, in: .rect(cornerRadius: Radius.thumbnail, style: .continuous))
        .sensoryFeedback(.success, trigger: copied) { _, new in new }
    }
}

struct MarkdownTable: View {
    let header: [AttributedString]
    let rows: [[AttributedString]]

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: Spacing.l, verticalSpacing: Spacing.s) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                        Text(cell).font(.subheadline.weight(.semibold))
                    }
                }
                Divider()
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(cell).font(.subheadline)
                        }
                    }
                }
            }
            .padding(Spacing.m)
        }
        .scrollIndicators(.hidden)
        .background(.fill.quaternary, in: .rect(cornerRadius: Radius.control, style: .continuous))
    }
}

/// A paragraph with links to missing fiches is read with "Fiche manquante" after each of them,
/// since the dotted underline that marks them is not spoken.
struct MissingNoteHint: ViewModifier {
    let text: AttributedString

    func body(content: Content) -> some View {
        if let spoken {
            content.accessibilityLabel(Text(verbatim: spoken))
        } else {
            content
        }
    }

    private var spoken: String? {
        guard text.runs.contains(where: { $0[MissingNoteAttribute.self] == true }) else { return nil }
        var result = ""
        for run in text.runs {
            result += String(text[run.range].characters)
            if run[MissingNoteAttribute.self] == true { result += " (\(CommonCopy.missingNote))" }
        }
        return result
    }
}

enum Pasteboard {
    @MainActor
    static func copy(_ string: String) {
        #if os(iOS)
        UIPasteboard.general.string = string
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #endif
    }
}
