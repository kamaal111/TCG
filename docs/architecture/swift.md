# Swift ownership

SwiftPM targets express the dependency direction. Run `just lint-app` to check the resolved manifest declarations and SwiftSyntax rules.

| Owner                                                  | Responsibility                                                                          |
| ------------------------------------------------------ | --------------------------------------------------------------------------------------- |
| TCGApp                                                 | Construct live dependencies, inject destinations and manage scene lifecycle             |
| TCGOfflineStorage                                      | Offline authentication grants, protected files and SQLite snapshots                     |
| TCGCardsCore                                           | List selection, page identity, tag state and mutation error mapping                     |
| TCGCollectionsCore                                     | Collection preferences, binder page cache and slot rules                                |
| TCGSearchCore and TCGWishlistCore                      | Independent search and wishlist operations, history, account snapshots and cancellation |
| TCGCards, TCGSearch, TCGWishlist, TCGSets, TCGSettings | Screens, presentation models and feature entry points                                   |
| TCGCardDetails                                         | Shared card detail destinations, variants, artwork and wishlist feedback                |
| TCGPreferences                                         | Shared display preferences, account synchronization and price privacy                   |
| TCGListSupport                                         | Feature-specific query defaults, game selection and cached list policy                  |
| TCGListCore                                            | Request identity, row identity, page depth, cancellation and cursor validation          |
| TCGDomain and TCGContracts                             | Foundation-only values and small protocols expressed in those values                    |
| TCGClient                                              | OpenAPI models, HTTP mapping, preview clients and transport-specific contracts          |
| TCGCache, TCGImageLoading and TCGUtils                 | Shared infrastructure and storage primitives                                            |

## State ownership

Use one observable owner for each piece of mutable state. A screen model owns selection, focus, presentation and task scheduling. An operation owns refresh, account scoping and invalidation. Pass immutable values or capabilities into operations. For example, CardTagStore takes a CardTagClient and a clock, so a test can exercise expiry without constructing the full API client.

Start each asynchronous list read with ListRequest.begin(). Check isCurrent after suspension and before publishing. Only the matching request can finish. On cancellation invalidate the request and leave committed rows intact. Use TCGCollectionListSession.read for multi-page refreshes and append for single pages. Check its return value before publishing metadata.

Shared values live in TCGDomain when they can stand alone. Keep generated transport details in TCGClient. Preserve coding keys and account namespaces when moving persisted models. Existing feature APIs may still expose handwritten client values. Move a value together with its mapping and callers when extracting its capability.

Use package access for collaboration inside TCGFeatures. Expose public entry points only for consumers in another package. Wire each new test target into the appropriate Xcode test plan.
