import HubCore
import SwiftUI

/// The values a `NoteCard` shows, apart from its generic body, banner and menu.
public enum NoteCardModel {
    public struct Header {
        public var type: String
        public var typeWord: String
        public var space: SpaceKind
        public var spaceWord: String

        public init(type: String, typeWord: String, space: SpaceKind, spaceWord: String) {
            self.type = type
            self.typeWord = typeWord
            self.space = space
            self.spaceWord = spaceWord
        }
    }

    public enum Fact: Identifiable {
        /// A chip that filters the map (folder, topic).
        case chip(id: String, title: String, symbol: String?, accessibilityHint: String?, action: @MainActor () -> Void)
        /// A plain fact; `warning` draws it in the pending text colour with its symbol.
        case text(id: String, title: String, symbol: String?, warning: Bool)

        public var id: String {
            switch self {
            case .chip(let id, _, _, _, _), .text(let id, _, _, _): id
            }
        }
    }

    public struct Row: Identifiable {
        public var id: String
        public var title: String
        public var type: String
        public var context: String
        public var trailing: String?
        public var space: SpaceKind?
        public var isExpired: Bool
        public var accessibilityLabel: String

        public init(
            id: String, title: String, type: String, context: String, trailing: String? = nil, space: SpaceKind? = nil,
            isExpired: Bool = false, accessibilityLabel: String
        ) {
            self.id = id
            self.title = title
            self.type = type
            self.context = context
            self.trailing = trailing
            self.space = space
            self.isExpired = isExpired
            self.accessibilityLabel = accessibilityLabel
        }
    }

    public struct Section: Identifiable {
        public enum Items {
            case rows([Row])
            /// Collapsed groups, one per topic ("Même sujet").
            case topics([TopicGroup])
        }

        public struct TopicGroup: Identifiable {
            public var topic: String
            public var rows: [Row]
            public var id: String { topic }

            public init(topic: String, rows: [Row]) {
                self.topic = topic
                self.rows = rows
            }
        }

        public var id: String
        public var title: String
        public var content: Items
        /// Shown under the title when the section is empty or partial ("1 fiche manquante").
        public var footnote: String?

        public init(id: String, title: String, content: Items, footnote: String? = nil) {
            self.id = id
            self.title = title
            self.content = content
            self.footnote = footnote
        }
    }

    public struct Navigation {
        public var backTitle: String
        public var forwardTitle: String
        public var canGoBack: Bool
        public var canGoForward: Bool
        public var back: @MainActor () -> Void
        public var forward: @MainActor () -> Void

        public init(
            backTitle: String, forwardTitle: String, canGoBack: Bool, canGoForward: Bool,
            back: @escaping @MainActor () -> Void, forward: @escaping @MainActor () -> Void
        ) {
            self.backTitle = backTitle
            self.forwardTitle = forwardTitle
            self.canGoBack = canGoBack
            self.canGoForward = canGoForward
            self.back = back
            self.forward = forward
        }
    }
}

/// The fiche (DESIGN §7.12.7): one component for the iPhone sheet, the Duo trailing pane, the
/// Mac inspector and its own Mac window. Header, title and id, facts, the body, then Liens,
/// Proches and Même sujet. It takes words and values; the feature builds them.
public struct NoteCard<Content: View, Banner: View, Menu: View>: View {
    public typealias Header = NoteCardModel.Header
    public typealias Fact = NoteCardModel.Fact
    public typealias Row = NoteCardModel.Row
    public typealias Section = NoteCardModel.Section
    public typealias Navigation = NoteCardModel.Navigation

    let header: Header
    let title: String
    let identifier: String
    let facts: [Fact]
    let summary: String?
    let isPeek: Bool
    let sections: [Section]
    let navigation: Navigation?
    let menuTitle: String
    let open: @MainActor (String) -> Void
    let bodyContent: Content
    let banner: Banner
    let menu: Menu
    let titleLanguage: Locale.Language?
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(
        header: Header, title: String, identifier: String, facts: [Fact], summary: String?, isPeek: Bool = false,
        sections: [Section], navigation: Navigation?, menuTitle: String,
        titleLanguage: Locale.Language? = Locale.Language(identifier: "en"),
        open: @escaping @MainActor (String) -> Void,
        @ViewBuilder body: () -> Content, @ViewBuilder banner: () -> Banner, @ViewBuilder menu: () -> Menu
    ) {
        self.header = header
        self.title = title
        self.identifier = identifier
        self.facts = facts
        self.summary = summary
        self.isPeek = isPeek
        self.sections = sections
        self.navigation = navigation
        self.menuTitle = menuTitle
        self.titleLanguage = titleLanguage
        self.open = open
        bodyContent = body()
        self.banner = banner()
        self.menu = menu()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            headerLine
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(spokenTitle)
                    .font(.system(.title2, weight: .semibold))
                    .lineLimit(isPeek ? 2 : nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if isPeek, let summary {
                    Text(summary)
                        .font(.hub.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text(verbatim: identifier)
                        .font(.hub.ref(.footnote))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            if !isPeek {
                factsView
                banner
                bodyContent
                ForEach(sections) { section in sectionView(section) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The title tagged with its language, so VoiceOver switches voice (DESIGN §7.12.13).
    private var spokenTitle: AttributedString {
        var text = AttributedString(title)
        if let code = titleLanguage?.languageCode?.identifier { text.languageIdentifier = code }
        return text
    }

    /// At accessibility sizes the type and space take their own line, the buttons the next one,
    /// so the type's word never breaks inside itself.
    @ViewBuilder
    private var headerLine: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                headerIdentity
                HStack(spacing: Spacing.s) { headerButtons }
                    .buttonStyle(.borderless)
                    .tint(Color.hub.tint)
            }
        } else {
            HStack(alignment: .center, spacing: Spacing.s) {
                headerIdentity
                Spacer(minLength: Spacing.s)
                headerButtons
            }
            .buttonStyle(.borderless)
            .tint(Color.hub.tint)
        }
    }

    private var headerIdentity: some View {
        FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.xs) {
            TypeGlyph(type: header.type, word: header.typeWord, showsWord: true)
            Text(verbatim: "·").foregroundStyle(.tertiary)
            HStack(spacing: Spacing.xs) {
                SpaceMarker(header.space)
                Text(header.spaceWord).foregroundStyle(.secondary)
            }
        }
        .font(.hub.footnote.weight(.semibold))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var headerButtons: some View {
        if let navigation {
            Button(action: navigation.back) {
                Label(navigation.backTitle, systemImage: "chevron.backward")
                    .labelStyle(.iconOnly)
                    .hubTouchTarget()
            }
            .disabled(!navigation.canGoBack)
            .keyboardShortcut("[", modifiers: .command)
            Button(action: navigation.forward) {
                Label(navigation.forwardTitle, systemImage: "chevron.forward")
                    .labelStyle(.iconOnly)
                    .hubTouchTarget()
            }
            .disabled(!navigation.canGoForward)
            .keyboardShortcut("]", modifiers: .command)
        }
        SwiftUI.Menu {
            menu
        } label: {
            Label(menuTitle, systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .hubTouchTarget()
        }
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var factsView: some View {
        FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.s) {
            ForEach(facts) { fact in
                switch fact {
                case .chip(_, let title, let symbol, let hint, let action):
                    Button(action: action) {
                        Chip(title, symbol: symbol, tone: .tint)
                            .hubTouchTarget(width: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(hint ?? "")
                case .text(_, let title, let symbol, let warning):
                    HStack(spacing: Spacing.xs) {
                        if let symbol { Image(systemName: symbol).imageScale(.small) }
                        Text(title)
                    }
                    .font(.hub.footnote)
                    .foregroundStyle(warning ? Color.hub.statusPendingText : .secondary)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder
    private func sectionView(_ section: Section) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(section.title)
                .hubSectionHeaderStyle()
                .accessibilityAddTraits(.isHeader)
            if let footnote = section.footnote {
                Text(footnote)
                    .font(.hub.footnote)
                    .foregroundStyle(.tertiary)
            }
            switch section.content {
            case .rows(let rows):
                rowList(rows)
            case .topics(let groups):
                ForEach(groups) { group in
                    TopicDisclosure(topic: group.topic, count: group.rows.count) {
                        rowList(group.rows)
                    }
                }
            }
        }
        .padding(.top, Spacing.xs)
    }

    private func rowList(_ rows: [Row]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                Button {
                    open(row.id)
                } label: {
                    NoteRow(
                        title: row.title, type: row.type, context: [.text(row.context)], trailingText: row.trailing,
                        space: row.space, isExpired: row.isExpired, density: .compact,
                        accessibilityLabel: row.accessibilityLabel
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if row.id != rows.last?.id {
                    Divider().padding(.leading, HubSize.statusGlyph + Spacing.m)
                }
            }
        }
    }
}

/// A collapsed topic of "Même sujet".
struct TopicDisclosure<Content: View>: View {
    let topic: String
    let count: Int
    @ViewBuilder let content: () -> Content
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            content()
        } label: {
            HStack(spacing: Spacing.s) {
                Chip(topic, symbol: "number", tone: .neutral, size: .small)
                Text(count, format: .number)
                    .font(.hub.meta)
                    .foregroundStyle(.secondary)
            }
        }
        .tint(.secondary)
    }
}

/// Three redacted lines where the body will be (DESIGN §7.12.11, "Fiche body loading").
public struct NoteBodyPlaceholder: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            ForEach(0..<3, id: \.self) { line in
                RoundedRectangle.hub(4)
                    .fill(.fill.tertiary)
                    .frame(height: 12)
                    .frame(maxWidth: line == 2 ? 180 : .infinity, alignment: .leading)
            }
        }
        .shimmering()
        .accessibilityHidden(true)
    }
}
