# Adding a feature

Start by naming the domain that owns the data, the existing screen with the closest interaction, and the user-visible difference. Follow a production example through its tests before adding a new abstraction.

| Task                           | Start with                                                                                                                                                         | Preserve                                                         |
| ------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------- |
| Account-scoped searchable list | [Wishlist](../../app/Modules/TCGFeatures/Sources/TCGWishlist/TCGWishlistScreen.swift) and [list operation](../../server/src/wishlist/application/list-wishlist.ts) | Account isolation, cache invalidation, filter identity and retry |
| Catalog browsing               | [Sets](../../app/Modules/TCGFeatures/Sources/TCGSets/Views/Screens/TCGSetsScreen.swift)                                                                            | Grouping, ownership, page metadata and continuation              |
| Validated mutation             | [Card form](../../app/Modules/TCGFeatures/Sources/TCGCards/Views/Screens/TCGCardFormScreen.swift) and [mutations](../../server/src/cards/application/mutations.ts) | Validation, duplicate submission protection and pricing          |
| New settings destination       | [Settings composition](../../app/Modules/TCGApp/Sources/TCGApp/TCGAppSettings.swift)                                                                               | Authentication gating and destination injection                  |
| Transport change               | [Client endpoint skill](../../.agents/skills/tcg-client-endpoint/SKILL.md)                                                                                         | OpenAPI compatibility and typed failure mapping                  |

1. Describe success, empty results, authorization, retries and stale results in tests. For a mutation include the affected cached reads.
2. Select the [screen pattern](design-system.md). Reuse registered controls and localize new copy in the owning target.
3. Put business rules and operations in the [Swift](swift.md) or [server](server.md) owner. Add a capability only where callers need a new operation.
4. Compose dependencies at the app or request boundary. Keep production credentials and live networking outside previews.
5. Check the same interaction on both platforms. Review intentional visual differences using the [snapshot workflow](../../.agents/skills/swift-snapshot-testing/SKILL.md).
6. Run `just quality` and the matching final verification from [AGENTS.md](../../AGENTS.md).

## Worked example

For a new Wishlist filter, extend the typed list option and the existing controls. Include its value in the query, cache key and cursor scope. Change the validated server query, repository filter and continuation test together. Test clearing the filter while a continuation is loading. The old response must leave the new rows untouched. A filtered empty page shows no matches, while an unfiltered empty Wishlist explains how to save a printing.
