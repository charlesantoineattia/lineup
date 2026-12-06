import Foundation

/// The fuzzy match of Recherche and the palette (DESIGN §3.5): every typed word must be found
/// in one of the item's fields, accents, case and apostrophes ignored. A word that starts a
/// field's word scores best, then a word found inside, then the letters in order (`pgin` finds
/// "paginate"), which only counts for words of three letters or more.
enum SearchMatcher {
    struct Field: Sendable {
        var text: String
        /// Title 3, refs 3, context 2, keywords 1.
        var weight: Int

        init(_ text: String, weight: Int) {
            self.text = text
            self.weight = weight
        }
    }

    /// Lower case, no accents, curly apostrophes and dashes made plain.
    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "fr_FR"))
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2013}", with: "-")
            .replacingOccurrences(of: "\u{2014}", with: "-")
    }

    static func tokens(_ query: String) -> [String] {
        normalize(query)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    /// The item's score for the query, `nil` when a word is missing. Higher is better.
    static func score(_ query: String, fields: [Field]) -> Int? {
        score(tokens: tokens(query), fields: fields.map { Field(normalize($0.text), weight: $0.weight) })
    }

    /// `fields` already normalized: the index normalizes once, the query on every key.
    static func score(tokens: [String], fields: [Field]) -> Int? {
        guard !tokens.isEmpty else { return nil }
        var total = 0
        for token in tokens {
            var best = 0
            for field in fields where !field.text.isEmpty {
                best = max(best, quality(of: token, in: field.text) * field.weight)
            }
            guard best > 0 else { return nil }
            total += best
        }
        if tokens.count > 1, let title = fields.first, title.text.contains(tokens.joined(separator: " ")) {
            total += 20 * title.weight
        }
        return total
    }

    /// 0 when absent; 100 for the whole field, 60 at a word start, 30 inside a word, 10 to 18
    /// for the letters in order.
    static func quality(of token: String, in text: String) -> Int {
        if text == token { return 100 }
        if text.hasPrefix(token) { return 70 }
        var found = false
        var start = text.startIndex
        while let range = text.range(of: token, range: start..<text.endIndex) {
            if range.lowerBound == text.startIndex || isSeparator(text[text.index(before: range.lowerBound)]) { return 60 }
            found = true
            start = text.index(after: range.lowerBound)
        }
        if found { return 30 }
        guard token.count >= 3 else { return 0 }
        return subsequenceQuality(of: token, in: text)
    }

    private static func isSeparator(_ character: Character) -> Bool {
        !(character.isLetter || character.isNumber)
    }

    /// The letters of `token` in order inside one word of `text`, closer letters scoring
    /// higher. Spreading across words would match almost anything in a long title.
    private static func subsequenceQuality(of token: String, in text: String) -> Int {
        var best = 0
        for word in text.split(whereSeparator: isSeparator) where word.count >= token.count {
            guard word.first == token.first else { continue }
            var gaps = 0
            var index = word.startIndex
            var matched = true
            for character in token {
                guard let found = word[index...].firstIndex(of: character) else {
                    matched = false
                    break
                }
                gaps += word.distance(from: index, to: found)
                index = word.index(after: found)
            }
            if matched {
                best = max(best, max(10, 18 - gaps))
            }
        }
        return best
    }
}
