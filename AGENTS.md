# SwiftSearcher

A tiny, dependency-free Swift package that provides a multilingual, typo-tolerant,
relevance-ranked search/filter engine over Foundation-only value types (no SwiftUI,
SwiftData, or third-party dependencies).

## Build & run

```bash
swift build
swift test
```

To run a single test:

```bash
swift test --filter SwiftSearcherTests.test_diacritic_insensitive
```

## Constraints

- swift-tools-version: 5.9
- Platforms: iOS 13+, macOS 10.15+, tvOS 13+, watchOS 6+
- No explicit language mode / concurrency setting is declared in `Package.swift`
  (no `swiftLanguageMode` or strict-concurrency flags); the package uses the
  toolchain's default for tools-version 5.9.
- This package is consumed by fridgeapp. Do not rename, remove, or re-type any
  public symbol without a version bump and an explicit note in the final report.

## Architecture

- Single target `SwiftSearcher` (library product of the same name), single file
  `Sources/SwiftSearcher/SwiftSearcher.swift`.
- Public types: `SearchField` (weighted text field), `SearchBoosts` (favorite/usage/
  recency signals), `SwiftSearcherOptions` (fuzzy-matching tuning), `SearchResult<ID>`.
- Public entry points on the `SwiftSearcher` enum: `rank(query:items:fields:id:boosts:options:)`,
  `matchingIDs(query:items:fields:id:options:)`, plus standalone helpers
  `normalize(_:)`, `tokenize(_:)`, `levenshtein(_:_:)`.
- Matching logic (tokenize → per-token tier scoring → AND requirement → boost/tiebreak
  sort) lives entirely in private helpers on `SwiftSearcher`.

## Testing

- XCTest, in `Tests/SwiftSearcherTests/SwiftSearcherTests.swift` (single test class,
  19 test methods, uses `@testable import SwiftSearcher`).
- Covers: normalization/diacritics, tokenization, Levenshtein distance, word-order
  independence, typo tolerance (fuzzy on/off), hyphen/space tag equivalence, title-vs-tag
  ranking, whitespace trimming, blank query and empty corpus, favorite/usage/recency
  boosts and tiebreaks, notes-field gating, and `matchingIDs` vs `rank` consistency.

## Conventions

- All public API lives on the `SwiftSearcher` enum (namespacing, no instances).
- Public structs use `public init` with default parameter values (e.g.
  `SearchField(_:weight:)`, `SearchBoosts(favorite:usage:lastUsed:)`).
- Every public type and function has a `///` doc comment explaining intent/behavior.
- Internal scoring constants and helper functions are marked `private`.

## Key docs

See [README.md](README.md) for usage examples, matching-algorithm details, and scoring tiers.
