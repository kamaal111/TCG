# Server feature structure

Register a feature through its route factory or auth module. Keep Zod request and response schemas under the domain's schemas directory. A handler under http/routes authenticates, validates, obtains request-scoped capabilities and returns an HTTP response. Thin single-repository reads can call the contract directly.

Use application functions for multi-step operations. [Wishlist listing](../../server/src/wishlist/application/list-wishlist.ts) accepts a validated query and the subset of pricing, repository and display operations it needs. [Card mutations](../../server/src/cards/application/mutations.ts) coordinate pricing and ownership. Stateful services expose a service.ts entry point. Keep pure computations under domain and providers in persistence or runtime.

Construct request-scoped dependencies in context.ts. Resolve authentication and preferred currency lazily after middleware. Constrain ownership in repositories. Preserve domain-specific errors, request IDs, response messages, and the [logging contract](../../server/docs/logging.md).

| Package              | Extension point                                                                     |
| -------------------- | ----------------------------------------------------------------------------------- |
| @tcg/domain          | Shared game and condition values                                                    |
| @tcg/card-search     | Search parsing and identifier normalization using [shared rules](../card-search.md) |
| @tcg/pagination      | Cursor validation, encoding, decoding and page slicing                              |
| @tcg/http/pagination | paginatedResponseSchema and serializePage with required entries and next_cursor     |

Import workspace packages through declared exports. Declare internal dependencies with workspace:* and include production package manifests, sources and runtime dependencies in the Docker image. Run the server architecture tests with `just test-server`. Add endpoint integration coverage for ownership, errors, empty pages and continuation.
