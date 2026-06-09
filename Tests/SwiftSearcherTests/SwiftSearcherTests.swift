import XCTest
@testable import SwiftSearcher

final class SwiftSearcherTests: XCTestCase {

    // MARK: - Fixture (a generic item with title / tags / notes fields)

    struct Item {
        let id: Int
        let title: String
        var tags: [String] = []
        var notes: String? = nil
        var favorite: Bool = false
        var usage: Int = 0
        var lastUsed: Date? = nil
    }

    let corpus: [Item] = [
        Item(id: 1, title: "Grilled Chicken Breast", tags: ["high-protein", "lunch"], usage: 3),
        Item(id: 2, title: "Chicken Rice Bowl", tags: ["meal-prep"], favorite: true, usage: 1),
        Item(id: 3, title: "Café Latte", tags: ["drink"]),
        Item(id: 4, title: "Piletina s rižom", tags: ["ručak"]),
        Item(id: 5, title: "Greek Yogurt", tags: ["snack", "high protein"], usage: 2),
        Item(id: 6, title: "Protein Pancakes", tags: ["breakfast"]),
        Item(id: 7, title: "Chicken Caesar Wrap", tags: ["lunch"])
    ]

    /// Default field mapping: title (1.0), tags (0.6), notes (0.4) — searchNotes is toggled by
    /// simply omitting the notes field.
    func search(_ query: String, in items: [Item], searchNotes: Bool = true,
                options: SwiftSearcherOptions = SwiftSearcherOptions()) -> [Int] {
        SwiftSearcher.rank(
            query: query,
            items: items,
            fields: { item in
                var f: [SearchField] = [
                    SearchField(item.title, weight: 1.0),
                    SearchField(item.tags.joined(separator: " "), weight: 0.6)
                ]
                if searchNotes, let n = item.notes { f.append(SearchField(n, weight: 0.4)) }
                return f
            },
            id: { $0.id },
            boosts: { SearchBoosts(favorite: $0.favorite, usage: $0.usage, lastUsed: $0.lastUsed) },
            options: options
        ).map { $0.id }
    }

    // MARK: - Normalization & tokenization

    func test_normalize_folds_case_and_diacritics() {
        XCTAssertEqual(SwiftSearcher.normalize("Café"), SwiftSearcher.normalize("cafe"))
        XCTAssertEqual(SwiftSearcher.normalize("RIŽOM"), SwiftSearcher.normalize("rizom"))
        XCTAssertEqual(SwiftSearcher.normalize("Jalapeño"), SwiftSearcher.normalize("jalapeno"))
    }

    func test_tokenize_splits_on_punctuation_and_whitespace() {
        XCTAssertEqual(SwiftSearcher.tokenize("high-protein"), ["high", "protein"])
        XCTAssertEqual(SwiftSearcher.tokenize("  Chicken   Rice  "), ["chicken", "rice"])
        XCTAssertTrue(SwiftSearcher.tokenize("   ").isEmpty)
    }

    func test_levenshtein() {
        XCTAssertEqual(SwiftSearcher.levenshtein("chiken", "chicken"), 1)
        XCTAssertEqual(SwiftSearcher.levenshtein("brest", "breast"), 1)
        XCTAssertEqual(SwiftSearcher.levenshtein("abc", "abc"), 0)
        XCTAssertEqual(SwiftSearcher.levenshtein("", "abc"), 3)
    }

    // MARK: - Core behaviors

    func test_diacritic_insensitive() {
        XCTAssertTrue(search("cafe", in: corpus).contains(3))
        XCTAssertTrue(search("rizom", in: corpus).contains(4))
    }

    func test_word_order_independent() {
        XCTAssertEqual(search("rice chicken", in: corpus), [2])
        XCTAssertEqual(search("chicken rice", in: corpus), [2])
    }

    func test_typo_tolerated_when_fuzzy_enabled() {
        XCTAssertTrue(search("chiken brest", in: corpus).contains(1))
    }

    func test_typo_rejected_when_fuzzy_disabled() {
        let opts = SwiftSearcherOptions(fuzzyEnabled: false)
        XCTAssertTrue(search("chiken brest", in: corpus, options: opts).isEmpty)
    }

    func test_hyphen_and_space_tags_are_equivalent() {
        let spaced = Set(search("high protein", in: corpus))
        let hyphen = Set(search("high-protein", in: corpus))
        XCTAssertTrue(spaced.contains(1))
        XCTAssertTrue(spaced.contains(5))
        XCTAssertEqual(spaced, hyphen)
    }

    func test_title_match_outranks_tag_match() {
        // id 6 "Protein Pancakes" matches in title; ids 1/5 only via tag.
        XCTAssertEqual(search("protein", in: corpus).first, 6)
    }

    func test_trims_whitespace() {
        XCTAssertEqual(search("  chicken  ", in: corpus), search("chicken", in: corpus))
        XCTAssertFalse(search("chicken", in: corpus).isEmpty)
    }

    func test_blank_query_returns_nothing() {
        XCTAssertTrue(search("   ", in: corpus).isEmpty)
        XCTAssertTrue(search("", in: corpus).isEmpty)
    }

    func test_no_false_positives() {
        XCTAssertTrue(search("xyz", in: corpus).isEmpty)
        XCTAssertTrue(search("pizza burrito", in: corpus).isEmpty)
    }

    // MARK: - Boosts

    func test_favorite_ranks_first() {
        let items = [Item(id: 10, title: "Chicken"), Item(id: 11, title: "Chicken", favorite: true)]
        XCTAssertEqual(search("chicken", in: items).first, 11)
    }

    func test_higher_usage_ranks_first() {
        let items = [Item(id: 20, title: "Chicken", usage: 0), Item(id: 21, title: "Chicken", usage: 10)]
        XCTAssertEqual(search("chicken", in: items).first, 21)
    }

    func test_more_recent_breaks_ties() {
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 9_000)
        let items = [Item(id: 30, title: "Chicken", lastUsed: older),
                     Item(id: 31, title: "Chicken", lastUsed: newer)]
        XCTAssertEqual(search("chicken", in: items).first, 31)
    }

    // MARK: - Field selection / notes gating

    func test_notes_searched_only_when_included() {
        let items = [Item(id: 40, title: "Mystery Dish", notes: "contains banana and oats")]
        XCTAssertFalse(search("banana", in: items, searchNotes: true).isEmpty)
        XCTAssertTrue(search("banana", in: items, searchNotes: false).isEmpty)
    }

    // MARK: - Edge cases

    func test_empty_corpus() {
        XCTAssertTrue(search("chicken", in: []).isEmpty)
    }

    func test_single_char_prefix_above_substring() {
        // "a" prefixes "Apple" (0.8) and is a substring of "Banana" (0.5) — both match, Apple first.
        let items = [Item(id: 50, title: "Apple"), Item(id: 51, title: "Banana")]
        XCTAssertEqual(search("a", in: items), [50, 51])
    }

    func test_matchingIDs_matches_rank_membership() {
        let set = SwiftSearcher.matchingIDs(
            query: "chicken",
            items: corpus,
            fields: { [SearchField($0.title), SearchField($0.tags.joined(separator: " "), weight: 0.6)] },
            id: { $0.id }
        )
        XCTAssertEqual(set, Set(search("chicken", in: corpus)))
    }
}
