import HubCore
import SwiftUI

/// A kb type's symbol in its colour, with its word when there is room (DESIGN §7.12.5).
public struct TypeGlyph: View {
    let type: String
    let word: String?
    let showsWord: Bool

    /// `word` is the type's French name ("Décision"); it is the accessibility label either way.
    public init(type: String, word: String?, showsWord: Bool = false) {
        self.type = type
        self.word = word
        self.showsWord = showsWord
    }

    public var body: some View {
        let category = KBCategory(type: type)
        HStack(spacing: Spacing.xs) {
            Image(systemName: KnowledgeSymbols.type(type))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(Color.hub.kb(category))
                .imageScale(.medium)
            if showsWord, let word {
                Text(word)
                    .foregroundStyle(Color.hub.kbText(category))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(word ?? type)
    }
}
