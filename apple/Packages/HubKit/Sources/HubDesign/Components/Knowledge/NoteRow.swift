import HubCore
import SwiftUI

/// A fiche in Liste, in the fiche's Liens and Proches, and in search results: an `ItemRow`
/// with the type glyph, the title, a context line and the creation age with the space marker
/// (DESIGN §7.12.8).
public struct NoteRow: View {
    let title: String
    let type: String
    let context: [ItemRow<EmptyView>.Part]
    let created: Date?
    let trailingText: String?
    let space: SpaceKind?
    let isExpired: Bool
    let density: RowDensity
    let accessibilityLabel: String
    let titleLanguage: Locale.Language?
    let unfolded: Binding<Bool>?
    let preview: String?

    /// - Parameters:
    ///   - context: "intelligent-home-agent · 3 liens", or "citée par" in the fiche.
    ///   - trailingText: replaces the age (a proche's score "0,72").
    ///   - preview: the first lines shown when the row is unfolded (Space on the Mac).
    public init(
        title: String, type: String, context: [ItemRow<EmptyView>.Part], created: Date? = nil,
        trailingText: String? = nil, space: SpaceKind? = nil, isExpired: Bool = false, density: RowDensity = .regular,
        accessibilityLabel: String, titleLanguage: Locale.Language? = Locale.Language(identifier: "en"),
        unfolded: Binding<Bool>? = nil, preview: String? = nil
    ) {
        self.title = title
        self.type = type
        self.context = context
        self.created = created
        self.trailingText = trailingText
        self.space = space
        self.isExpired = isExpired
        self.density = density
        self.accessibilityLabel = accessibilityLabel
        self.titleLanguage = titleLanguage
        self.unfolded = unfolded
        self.preview = preview
    }

    public var body: some View {
        ItemRow(
            title,
            titleLanguage: titleLanguage,
            leading: .symbol(KnowledgeSymbols.type(type), Color.hub.kb(KBCategory(type: type)), solid: true),
            context: context.map(Self.convert),
            trailing: trailing,
            space: space,
            isDimmed: isExpired,
            density: density,
            accessibilityLabel: accessibilityLabel,
            unfolded: unfolded
        ) {
            NotePreview(text: preview)
        }
    }

    private var trailing: ItemRow<NotePreview>.Trailing {
        if let trailingText { return .text(trailingText) }
        if let created { return .age(created) }
        return .none
    }

    private static func convert(_ part: ItemRow<EmptyView>.Part) -> ItemRow<NotePreview>.Part {
        switch part {
        case .text(let text): .text(text)
        case .ref(let text): .ref(text)
        case .status(let text, let status): .status(text, status)
        }
    }
}

/// The first lines of a fiche under its unfolded row.
public struct NotePreview: View {
    let text: String?

    public var body: some View {
        if let text {
            Text(text)
                .font(.hub.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(4)
                .padding(.top, Spacing.xs)
        }
    }
}
