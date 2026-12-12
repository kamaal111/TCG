# Card number search rules

Edit [the shared JSON](../config/card-search-rules.json) to change card number
patterns, marked-rule order, shorthand formatting, or Pokémon promo aliases.
The [server](../packages/card-search/src/card-search-rules.json) and
[SwiftPM build tool](../app/Modules/TCGClient/Sources/EmbedCardSearchRules/card-search-rules.json)
each use a relative symlink to that file.

## Extend an existing rule

- `marker` recognizes an explicit number marker. It uses noncapturing groups
  because the parsers capture the optional qualifier and the identifier around it.
- `numberPair` captures the first number, the separator, and the second number
  in that order. Each game's `pair` settings define how to rewrite the pair.
- Each game's `markedRules` array is tried in order after an explicit marker.
  Preserve the order unless the change is intended to alter how ambiguous input
  is interpreted.
- Pokémon `promo` captures the collector number followed by the promo suffix.
  Map a recognized suffix to its catalog expansion ID in `promoExpansions`.
  `setCode` recognizes set qualifiers. One Piece's `provider` pattern is used
  for server catalog and pricing lookups.

Use regex syntax that both JavaScript and Swift support for shared patterns.
Keep the capture groups in the same order and preserve their meaning when
editing an existing pattern.

## Change how a query works

- When adding a config field or rule kind, update the
  [server schema](../packages/card-search/src/rules.ts) and, for shared fields, the
  [Swift generator](../app/Modules/TCGClient/Sources/EmbedCardSearchRules/EmbedCardSearchRules.swift).
  SwiftPM embeds the input in the host tool through `.embedInCode`. The
  [build plugin](../app/Modules/TCGClient/Plugins/CardSearchRulesPlugin/CardSearchRulesPlugin.swift)
  runs the tool before compiling TCGClient, so invalid Swift regex literals or
  capture types fail the build.
- When changing parsing or normalization, trace the
  [server parser](../packages/card-search/src/index.ts) and the
  [Swift parser](../app/Modules/TCGClient/Sources/TCGClient/Search/CardNumberSearch.swift).
  When changing which owned cards match a set code or promo alias, trace
  [server catalog query construction](../server/src/card-pricing/catalog-query.ts)
  and Swift's `matchesCatalog`. Swift matches against the identifiers supplied
  by [offline Collection sync](../server/src/cards/application/offline-collection.ts).

## Verify the change

Add relevant input and expected matches to the
[shared regression cases](../app/Modules/TCGClient/Tests/TCGClientTests/Fixtures/CardSearchCases.json)
when a query class changes. Each case gives the game, input query, parsed
qualifier, normalized number, and an equivalent stored number. Both parsers run
these cases. For matching changes, also cover the affected online Collection or
catalog search and downloaded Collection paths.

```sh
pnpm --dir server exec vitest run src/card-search/query-cases.test.ts
just test-app-macos -only-testing:TCGClientTests/CardSearchRulesTests
```

Run `just ready` on macOS for changes that affect both consumers.
