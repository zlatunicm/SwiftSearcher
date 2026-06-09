# SwiftSearcher

[![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-orange.svg)](https://swift.org)
[![Platforms](https://img.shields.io/badge/platforms-iOS%20%7C%20macOS%20%7C%20tvOS%20%7C%20watchOS-blue.svg)](https://swift.org)
[![SPM](https://img.shields.io/badge/Swift%20Package%20Manager-compatible-brightgreen.svg)](https://swift.org/package-manager)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

A tiny, **dependency-free** search engine for Swift that's **multilingual, typo-tolerant, and relevance-ranked** — in about 60 lines of core logic.

It's a drop-in upgrade from the usual `localizedCaseInsensitiveContains` filter, which quietly fails in ways your users feel:

| You type… | Naive `contains` | SwiftSearcher |
|---|---|---|
| `cafe` (looking for **Café**) | ❌ no results | ✅ found |
| `rice chicken` (for **Chicken Rice Bowl**) | ❌ no results | ✅ found |
| `high protein` (for a **`high-protein`** tag) | ❌ no results | ✅ found |
| `chiken` (typo) | ❌ no results | ✅ found |
| anything | unordered | ✅ best match first |

**Foundation only.** No SwiftUI, no SwiftData, no third-party dependencies. Works on iOS, macOS, tvOS, and watchOS — and it's trivially unit-testable because it never touches the UI or a database.

---

## Features

- 🌍 **Diacritic- & case-insensitive** — `cafe` matches `Café`, `rizom` matches `rižom`. Essential for non-English languages.
- 🔀 **Word-order independent** — `rice chicken` and `chicken rice` both find *Chicken Rice Bowl*.
- ✂️ **Punctuation-smart** — `high protein` and `high-protein` are treated the same.
- 🩹 **Typo-tolerant** — bounded fuzzy matching (Levenshtein), gated so it never produces junk.
- 🏆 **Relevance-ranked** — title hits beat tag hits; favorites, popularity and recency break ties.
- 🧩 **Domain-agnostic** — describe any item as weighted text fields. Foods, products, contacts, notes… anything.
- 🪶 **Zero dependencies**, pure value types, ~60 lines of core logic.

---

## Installation

### Swift Package Manager (Xcode)

**File ▸ Add Package Dependencies…** and paste:

```
https://github.com/zlatunicm/SwiftSearcher.git
```

### Swift Package Manager (`Package.swift`)

```swift
dependencies: [
    .package(url: "https://github.com/zlatunicm/SwiftSearcher.git", from: "1.0.0")
],
targets: [
    .target(name: "MyApp", dependencies: ["SwiftSearcher"])
]
```

---

## Quick start

You describe each item as a list of **weighted text fields**. SwiftSearcher handles the rest.

```swift
import SwiftSearcher

struct Product {
    let sku: String
    let title: String
    let brand: String
    let keywords: [String]
    let isPinned: Bool
    let views: Int
}

let results = SwiftSearcher.rank(
    query: userText,                 // raw text — whitespace & accents handled for you
    items: products,
    fields: { p in [
        SearchField(p.title, weight: 1.0),                       // title matters most
        SearchField(p.brand, weight: 0.6),
        SearchField(p.keywords.joined(separator: " "), weight: 0.4)
    ]},
    id: { $0.sku },
    boosts: { p in SearchBoosts(favorite: p.isPinned, usage: p.views) }
)

// `results` is [SearchResult<String>], sorted by descending relevance.
let ranked = results.compactMap { r in products.first { $0.sku == r.id } }
```

### Keep your own sort — just filter

When a screen already has a sort order (e.g. "most recent") and you only want search to *filter*, use `matchingIDs`:

```swift
let matches = SwiftSearcher.matchingIDs(
    query: userText, items: products,
    fields: { [SearchField($0.title), SearchField($0.brand, weight: 0.6)] },
    id: { $0.sku }
)
let filtered = products.filter { matches.contains($0.sku) }   // original order preserved
```

---

## How matching works

1. **Normalize** query and fields with `folding([.caseInsensitive, .diacriticInsensitive, .widthInsensitive])` → `Café` ≈ `cafe`, `rižom` ≈ `rizom`.
2. **Tokenize** on any non-alphanumeric boundary → `high-protein` and `high protein` both become `["high", "protein"]`.
3. **Every query token must match** at least one field (logical AND) → word-order independent, and no false positives.
4. Each token scores against the best field token it hits, multiplied by that field's weight:

   | Match | Tier |
   |---|---|
   | exact token | 1.00 |
   | field token starts with query token | 0.80 |
   | substring | 0.50 |
   | fuzzy — edit distance 1 (tokens ≥ 4 chars) | 0.35 |
   | fuzzy — edit distance 2 (tokens ≥ 6 chars) | 0.20 |

5. **Boosts** nudge ties: `favorite` (+0.15) and `usage` (diminishing, capped +0.20). Final tiebreak: favorite → usage → recency.

### Options

```swift
SwiftSearcher.rank(
    query: text, items: items, fields: …, id: …,
    options: SwiftSearcherOptions(
        fuzzyEnabled: true,        // set false for strict matching only
        minFuzzyTokenLength: 4     // don't fuzzy-match very short tokens
    )
)
```

---

## Public helpers

These are public and independently useful:

```swift
SwiftSearcher.normalize("Café")           // "cafe"
SwiftSearcher.tokenize("high-protein")    // ["high", "protein"]
SwiftSearcher.levenshtein("chiken", "chicken")   // 1
```

---

## Performance

Matching is in-memory and runs in roughly `O(items × fields × tokens)` with cheap string ops — comfortably sub-frame for hundreds of items. For live "search as you type" over large datasets, debounce the input (e.g. ~250 ms) as you would with any filter.

---

## Tests

```bash
swift test
```

---

## License

[MIT](LICENSE) © Matej Zlatunic
