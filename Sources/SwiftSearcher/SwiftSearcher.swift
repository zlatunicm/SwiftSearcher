//
//  SwiftSearcher.swift
//  SwiftSearcher
//
//  A tiny, dependency-free, multilingual, typo-tolerant, relevance-ranked search engine.
//
//  Why it exists: the naive `localizedCaseInsensitiveContains` substring filter is
//  diacritic-SENSITIVE ("cafe" fails to match "Café"), order-dependent ("rice chicken"
//  misses "Chicken Rice Bowl"), and can't equate "high protein" with a "high-protein" tag.
//  SwiftSearcher fixes all three and ranks results by relevance.
//
//  Domain-agnostic: you describe each item as a set of weighted text fields. Works for
//  foods, products, contacts, notes — anything with searchable text.
//
//  Foundation-only. No SwiftUI / SwiftData / third-party dependencies.
//

import Foundation

// MARK: - Inputs

/// One searchable text field of an item, plus how much it counts toward relevance.
/// Higher weight = matches here rank higher (e.g. a title match beats a tag match).
public struct SearchField {
    public let text: String
    public let weight: Double

    public init(_ text: String, weight: Double = 1.0) {
        self.text = text
        self.weight = weight
    }
}

/// Optional ranking signals that nudge otherwise-equal matches up the list.
public struct SearchBoosts {
    /// Pinned / favorited items get a flat boost.
    public var favorite: Bool
    /// Reuse / popularity count (diminishing boost, capped).
    public var usage: Int
    /// Most-recent-use timestamp; used as a final tiebreak (newer first).
    public var lastUsed: Date?

    public init(favorite: Bool = false, usage: Int = 0, lastUsed: Date? = nil) {
        self.favorite = favorite
        self.usage = usage
        self.lastUsed = lastUsed
    }

    public static let none = SearchBoosts()
}

/// Tuning knobs.
public struct SwiftSearcherOptions {
    /// Enable Levenshtein typo tolerance (lowest score tier, gated by token length).
    public var fuzzyEnabled: Bool
    /// Minimum token length before fuzzy matching is considered (avoids noise on short tokens).
    public var minFuzzyTokenLength: Int

    public init(fuzzyEnabled: Bool = true, minFuzzyTokenLength: Int = 4) {
        self.fuzzyEnabled = fuzzyEnabled
        self.minFuzzyTokenLength = minFuzzyTokenLength
    }
}

// MARK: - Output

public struct SearchResult<ID: Hashable>: Equatable {
    public let id: ID
    /// Higher = more relevant.
    public let score: Double

    public init(id: ID, score: Double) {
        self.id = id
        self.score = score
    }
}

// MARK: - Engine

public enum SwiftSearcher {

    // Match tiers (multiplied by each field's weight). Higher = more relevant.
    private static let exactScore: Double = 1.0
    private static let prefixScore: Double = 0.8
    private static let substringScore: Double = 0.5
    private static let fuzzy1Score: Double = 0.35   // Levenshtein distance 1
    private static let fuzzy2Score: Double = 0.20   // Levenshtein distance 2 (longer tokens only)

    // MARK: Public helpers (independently useful / testable)

    /// Case-, diacritic- and width-insensitive normalization (the folding Apple recommends for
    /// user-facing search). "Café" → "cafe", "rižom" → "rizom", fullwidth → halfwidth.
    public static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    /// Normalize, then split on any non-alphanumeric boundary, so "high-protein" and
    /// "high protein" both tokenize to `["high", "protein"]`.
    public static func tokenize(_ s: String) -> [String] {
        normalize(s)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// Classic bounded Levenshtein edit distance (two-row dynamic programming).
    public static func levenshtein(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var prev = Array(0...y.count)
        var cur = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            cur[0] = i
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                cur[j] = Swift.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &cur)
        }
        return prev[y.count]
    }

    // MARK: Search

    /// Rank `items` against `query`.
    ///
    /// Every query token must match at least one field of an item (logical AND) — that gives
    /// word-order independence and prevents false positives. Each token scores against the best
    /// field it hits (exact > prefix > substring > fuzzy), multiplied by that field's weight.
    ///
    /// - Parameters:
    ///   - query: The raw user text (leading/trailing whitespace and accents are handled for you).
    ///   - items: The candidates to search.
    ///   - fields: Returns the weighted searchable fields for an item.
    ///   - id: Returns a stable identifier for an item (so you can map results back).
    ///   - boosts: Optional ranking signals (favorite / usage / recency). Defaults to none.
    ///   - options: Fuzzy tuning. Defaults to fuzzy on for tokens ≥ 4 chars.
    /// - Returns: Matching items as `SearchResult`, sorted by descending relevance.
    public static func rank<Item, ID: Hashable>(
        query: String,
        items: [Item],
        fields: (Item) -> [SearchField],
        id: (Item) -> ID,
        boosts: ((Item) -> SearchBoosts)? = nil,
        options: SwiftSearcherOptions = SwiftSearcherOptions()
    ) -> [SearchResult<ID>] {
        let queryTokens = tokenize(query)
        guard !queryTokens.isEmpty else { return [] }

        var ranked: [(result: SearchResult<ID>, favorite: Bool, usage: Int, recency: TimeInterval)] = []
        ranked.reserveCapacity(items.count)

        for item in items {
            // Tokenize each field exactly once for this item.
            let itemFields: [(weight: Double, tokens: [String])] = fields(item).map {
                (weight: $0.weight, tokens: tokenize($0.text))
            }

            var total = 0.0
            var matchedAll = true
            for queryToken in queryTokens {
                var best = 0.0
                for field in itemFields where !field.tokens.isEmpty {
                    for fieldToken in field.tokens {
                        let tier = tierScore(
                            query: queryToken,
                            field: fieldToken,
                            fuzzy: options.fuzzyEnabled,
                            minFuzzy: options.minFuzzyTokenLength
                        )
                        if tier > 0 {
                            best = Swift.max(best, tier * field.weight)
                        }
                    }
                }
                // AND requirement: a query token matching nothing disqualifies the item.
                if best == 0 { matchedAll = false; break }
                total += best
            }
            guard matchedAll else { continue }

            let boost = boosts?(item) ?? .none
            if boost.favorite { total += 0.15 }
            total += Swift.min(Double(boost.usage) * 0.02, 0.2)

            let recency = (boost.lastUsed ?? .distantPast).timeIntervalSince1970
            ranked.append((SearchResult(id: id(item), score: total), boost.favorite, boost.usage, recency))
        }

        ranked.sort { lhs, rhs in
            if lhs.result.score != rhs.result.score { return lhs.result.score > rhs.result.score }
            if lhs.favorite != rhs.favorite { return lhs.favorite }
            if lhs.usage != rhs.usage { return lhs.usage > rhs.usage }
            return lhs.recency > rhs.recency
        }

        return ranked.map { $0.result }
    }

    /// Convenience: just the matching ids (relevance order). Handy when you want to keep your own
    /// sort order and only need a membership test.
    public static func matchingIDs<Item, ID: Hashable>(
        query: String,
        items: [Item],
        fields: (Item) -> [SearchField],
        id: (Item) -> ID,
        options: SwiftSearcherOptions = SwiftSearcherOptions()
    ) -> Set<ID> {
        Set(rank(query: query, items: items, fields: fields, id: id, options: options).map { $0.id })
    }

    // MARK: Private

    /// Best tier for one query token against one field token. 0 = no match.
    private static func tierScore(query qt: String, field ft: String, fuzzy: Bool, minFuzzy: Int) -> Double {
        if ft == qt { return exactScore }
        if ft.hasPrefix(qt) { return prefixScore }
        if ft.contains(qt) { return substringScore }
        if fuzzy && qt.count >= minFuzzy && ft.count >= minFuzzy {
            let d = levenshtein(qt, ft)
            if d == 1 { return fuzzy1Score }
            if d == 2 && qt.count >= 6 { return fuzzy2Score }
        }
        return 0
    }
}
