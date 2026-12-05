# API guide

[Back to README](../../README.md) · [Server guide](../README.md)

The Hono API is mounted under `/app-api`. Routes and Zod schemas in `server/src/`
define the contract. The generated [OpenAPI YAML](../../app/Modules/TCGClient/Sources/TCGClient/openapi.yaml)
contains exact request/response schemas and status codes. With a local server
running, browse `http://localhost:8080/doc`, `/spec.json`, or `/spec.yaml`.

## Routes

| Method | Path                          | Purpose                                                      |
| ------ | ----------------------------- | ------------------------------------------------------------ |
| GET    | `/health/ping`                | Public liveness response `{"message":"PONG"}`                |
| POST   | `/app-api/auth/sign-up/email` | Create an email/password account                             |
| POST   | `/app-api/auth/sign-in/email` | Sign in and receive credentials                              |
| POST   | `/app-api/auth/sign-out`      | Invalidate the current session                               |
| GET    | `/app-api/auth/session`       | Retrieve session/user information                            |
| GET    | `/app-api/auth/token`         | Issue an API JWT using a session token                       |
| GET    | `/app-api/cards`              | List owned cards, optionally filtered by `game`, with prices |
| POST   | `/app-api/cards`              | Create an owned card; returns 201 with card and price        |
| PUT    | `/app-api/cards/{cardId}`     | Fully replace an owned card's editable fields and quantities |
| DELETE | `/app-api/cards/{cardId}`     | Delete an owned card; returns 204                            |
| GET    | `/app-api/cards/export`       | Export a page of owned cards and purchase history            |
| GET    | `/app-api/wishlist`           | List a page of saved printings                               |
| GET    | `/app-api/pricing/search`     | Search by required `game` and `query`                        |
| GET    | `/app-api/images/{imageKey}`  | Public card image proxy; supports conditional requests       |

Collection and pricing routes require authentication. Collection reads/writes are
scoped to the authenticated user. Missing and other users' cards both return
404 with `CARD_NOT_FOUND`. Image URLs are public so image loading does not need
the app's auth middleware.

## Pagination

Cards, Wishlist, Pricing Search, and Card Export return a page with an
`entries` array and a `next_cursor` value. Omit `cursor` for the first request.
For subsequent requests, pass the returned cursor with the same filters and
search query. A null cursor ends the list. Each endpoint defines its entry type.
Cards and Wishlist include set and illustrator choices alongside the page.

## Authentication

Email/password authentication is implemented with Better Auth and the Kamaal
Hono auth module. Email verification is not required by the current configuration.
Sign-up accepts `name`, `email`, and `password`; sign-in accepts `email` and
`password`. Successful sign-up/sign-in responses include:

| Header                   | Meaning                                                        |
| ------------------------ | -------------------------------------------------------------- |
| `set-auth-token`         | JWT for normal authenticated API requests                      |
| `set-auth-token-expiry`  | JWT lifetime in seconds, encoded as a string                   |
| `set-session-token`      | Session credential used to issue fresh JWTs                    |
| `set-session-update-age` | Interval in seconds after which the session should be verified |

Send `Authorization: Bearer <JWT>` for normal native-client requests. To refresh,
call `GET /app-api/auth/token` with `Authorization: Bearer <session-token>`;
that endpoint requires the session credential and rejects the issued JWT. It
returns a token body and updated credential headers. The default session lifetime
is 30 days, session update age one day, and JWT lifetime seven days.

The Swift client delegates storage, refresh, and sign-out behavior to KamaalAuth
through `TCGAuthRequestHooks`, `AuthTokenIssuer`, and authorization middleware.
Use those existing adapters when adding native-client operations.

## Owned-card contract

Games use `pokemon` and `one_piece`. Conditions are `mint`, `near_mint`,
`excellent`, `good`, `played`, and `damaged`. Create and update share this payload:

```json
{
  "game": "one_piece",
  "name": "Monkey D. Luffy",
  "set_name": "Romance Dawn",
  "card_number": "OP01-003",
  "notes": "Alternate art",
  "quantities": [
    { "condition": "near_mint", "quantity": 2 },
    { "condition": "played", "quantity": 1 }
  ]
}
```

`name` and `set_name` are required, with lengths 1–200; `card_number` is 1–50.
Optional notes are trimmed, limited to 2000 characters, and cleared when omitted
or blank on replacement. `quantities` must contain at least one condition,
without duplicates, each with an integer quantity from 1 to 999. A `PUT` replaces
the full editable payload and quantity set. Card path IDs must be UUIDs.

Responses include a generated ID, identifying fields, notes, condition quantities,
timestamps, and a `price` object. Quantities are serialized in the condition order
listed above. The Cards list sorts newest entries first and accepts
`?game=pokemon` or `?game=one_piece` as a filter.

## Pricing behavior

`GET /app-api/pricing/search?game=pokemon&query=Charizard&search_by=card` returns
an ordered page of matches. Queries are trimmed and must be 2–200 characters. Each
priced match includes a UUID for that day's cached price, game, name, card number, pricing date,
fetch timestamp, and optional rarity, proxy image URL, headline, and market data.
The priced-card UUID is separate from an owned-card UUID and can change on the
next pricing date; it is not a permanent provider-card identity.

The default `SCRYDEX_CLIENT=static` uses sample data and synthetic fallback search
results. Set `SCRYDEX_CLIENT=real`, `SCRYDEX_API_KEY`, and `SCRYDEX_TEAM_ID` to use
live Scrydex. With `NODE_ENV=production`, startup requires the live provider and
rejects static or omitted client mode. Static mode is for development and tests.
Caches include provider source in their keys, so static and live
results are separate. Per-card prices are cached per UTC day;
PostgreSQL advisory locks coordinate concurrent misses.

### Catalog search

With the real Scrydex client, interactive queries search the SQLite catalog for
card names, translations, set names or codes, and Pokémon illustrators. Every
word must match the same printing. The final word can be a prefix, such as `rom` in `nami rom`.
Exact card numbers and language filters still apply. Pokémon set names made
entirely of digits, such as `151`, can also match the corresponding set.

Both `just release-server` and Devportal package the SQLite catalog pinned in
`server/card-catalog.json`. Release builds verify the checksum, catalog version,
nonempty set checklists for Pokémon and One Piece, and the Pokémon illustrator
index before packaging it. The server opens it read-only before starting. For
local real-mode development, `just dev-server` fetches the same artifact from
private GHCR.

The server requests uncached prices by known card ID and fetches image bytes on
proxy misses. Pokémon price requests include grading population counts.
Collection and wishlist pricing use the catalog to resolve missing identities.
Ambiguous owned cards stay unlinked, and wishlist matches must have the saved
printing key. Catalog updates are explicit operator actions.

### Browse and save without a price

`GET /app-api/pricing/search?game=pokemon&search_by=card&query=Charizard&include_prices=false`
returns the same catalog matches with artwork and ownership. It skips the quote
cache and Scrydex pricing. The server omits market fields and price timestamps.

To save a result, send its `catalog_printing` object to `POST /app-api/wishlist`.
For `POST /app-api/cards`, send that same object alongside the purchase details.
Both requests accept the existing `priced_card_id` form for results from priced
search. Use one reference per request.

### Update the catalog

Run `just update-card-catalog` from a terminal logged into the private registry.
It starts with the release pin, checks the expansion lists, and downloads cards
only for new sets or sets whose provider card or variant counts changed. If
nothing needs updating, it keeps the current pin. When there are changes, it
publishes and updates `server/card-catalog.json`. Commit the updated pin on
its own or with the server change that needs it.

The default cap is 25 requests. Run the same command to resume after an
interruption. The budget and downloaded pages are kept under
`~/.config/tcg/catalog-updates`. If a run reaches its cap, review the budget
before passing a higher one, for example `just update-card-catalog 40`.
The update uses Scrydex credentials already available in the environment
or in `~/.config/tcg/infrastructure.env`.

If Docker reports that Keychain access requires user interaction on macOS,
run the same `just update-card-catalog` command in the logged-in Terminal app.
Automation can launch a temporary executable `.command` file with
`open -a Terminal`. Have it change to the worktree, use the installed Node.js,
`just`, and Docker executables, and record the command's output and exit status
in private temporary files. The updater writes the verified pin itself.

### Recover an archived catalog

`just rebuild-card-catalog /path/to/archive` reconstructs a local
`catalog.sqlite` from a full metadata archive and prints coverage counts.
It uses zero Scrydex requests by default. To capture missing pages for a
deliberate full rebuild, pass the total request budget as the second argument.
The archive records every attempt across retries. Keep the archive in private
backup storage. Move the existing output before rebuilding into the same
archive again.

### Sets and checklists

Authenticated clients can list expansions with `GET /app-api/sets?game=pokemon` and filter
by `query`. Use `section=in_progress` for sets with owned cards, including completed sets.
Use `section=all` or omit `section` for sets with zero owned cards.
Use `section=all_sets` for a single list of owned and untouched sets. Set
`sort=owned_count_asc` or `sort=owned_count_desc` to order the selected section
by owned card count, with ties in catalog order. Start from the first page
if ownership changes the order or membership while paging a sorted list.
`GET /app-api/sets/pokemon/me2pt5/cards?filter=missing` returns collector-number slots and
the full set summary. Both responses use `next_cursor` for subsequent pages. Ownership
is calculated across the authenticated account's collections. List and checklist reads
use local catalog metadata. Opening `/app-api/sets/pokemon/me2pt5/cards/1` loads the
available priced printings for that slot.

For Pokémon checklists, `query` also matches part of an illustrator's name.
Repeat `illustrator` to match any selected full name, ignoring case. The first
page returns the full set's names in `available_illustrators`.

Use `view=printings` on both list and checklist requests to count progress and
filter ownership by catalog printing. Each checklist entry in this view carries
a `printing_key` and may include `variant_name` or `variant_index` for display.
Use the same view when continuing a page. Supply that `printing_key` as a query
parameter on the card-detail request to load pricing for just that printing.

The catalog stores complete provider expansion records, searchable printings,
rarity, and available Pokémon illustrator credits. Provider rows without a
collector number have no checklist slot. Routine
refreshes discover card and variant count changes. Metadata-only corrections
in older sets require a rebuild from updated source data.

### Search formats

The app's information button beside the search field explains these formats.
The API accepts the same plain-text input in `query` and uses it to search the
SQLite catalog. Use `search_by=all` to include illustrator matches for Pokémon
alongside card-name and card-number matches. `search_by=illustrator` limits Pokémon search to artist matches. Every
request still requires one game.

| Game      | Input                       | Meaning                                                |
| --------- | --------------------------- | ------------------------------------------------------ |
| Pokémon   | `Charizard` or `ダーテング` | Search by native name or available English translation |
| Pokémon   | `Charizard ex 199`          | Search by name and exact card number                   |
| Pokémon   | `sv5m 072/071`              | Search by expansion code and exact printed fraction    |
| Pokémon   | `sv5m_ja 72`                | Search a specific expansion ID and exact card number   |
| Pokémon   | `072/071`                   | Search by exact printed fraction across expansions     |
| One Piece | `OP14-069`                  | Search by full card ID                                 |
| One Piece | `Nami OP01-016`             | Search by name and full card ID                        |

Pokémon requests use Scrydex's unfiltered language endpoint, including English
and Japanese cards. Provider names remain in their native language in responses.
Scrydex's `name` index also matches English translations when available; missing
translations can require the native name or a set-and-number search. Broad searches
return the first 20 provider matches, so add a card number to narrow results.

Set-and-number shorthand recognizes short expansion IDs beginning with one to
four letters followed by a digit, such as `base1`, `sv3pt5`, and `sv5m`. An
unsuffixed ID searches that exact ID and its Japanese `_ja` counterpart; an
explicit language suffix targets only the supplied ID. IDs are case-insensitive.
Numeric card numbers ignore leading zeros, but printed fractions preserve both
leading zeros and the denominator. A secret rare such as `072/071` is valid.

For example, `sv5m 072/071` becomes
`(!expansion.id:sv5m OR !expansion.id:sv5m_ja) AND !printed_number:"072/071"`.
The slash must remain unescaped inside the quoted fraction: authenticated
provider checks found that an escaped slash returned no matches. Likewise,
`name:"Shiftry"` matches translated Japanese names, while directly querying
`translation.en.name` returned no matches for that known card.

See Scrydex's [card search documentation](https://scrydex.com/docs/pokemon/cards)
and [language documentation](https://scrydex.com/docs/pokemon/api-reference).
Static mode remains sample/synthetic data and does not validate live catalog matches.

### Pricing normalization

Normalization selects a supported base variant and raw Near Mint price. The
headline is the lowest Near Mint amount (`metric: "lowest_near_mint"`), with
optional market average and 7/30-day movements. Prices are not adjusted for the
condition or quantity of the user's owned copies, and do not select an alternate
art variant from free-form notes.

Owned-card pricing reports one of these statuses:

| Status        | Meaning                                                 |
| ------------- | ------------------------------------------------------- |
| `priced`      | A matching priced card has normalized market data       |
| `no_match`    | No provider card could be matched                       |
| `no_price`    | A card matched but has no usable normalized market data |
| `unavailable` | A collection-list item could not fetch pricing          |

The service reuses a saved provider identity when available; otherwise it searches
using name and card number, preferring number matches before name matches. This
matching is heuristic. `priced_card` is optional, and `priced` does not guarantee
every amount or trend field is present.

Collection listing tolerates individual lock timeouts and pricing-provider failures
as `unavailable`. Affected cards remain visible without prices, and provider
failures remain logged. Unexpected server failures still fail the request. Create/update persist the
card before pricing the response: a subsequent pricing error can return 503 even
though the card was saved. Re-list the collection before blindly retrying a failed
create, to avoid adding a duplicate entry.

## Images and errors

The pricing service registers image origins and returns the server's proxy URLs,
using `PUBLIC_BASE_URL` or `BETTER_AUTH_URL`. The image proxy serves cached bytes
with ETags and immutable cache headers, or materializes pending images. Temporary
busy/retry states can return 503 with `Retry-After`; missing images and exhausted
rows outside `fetching` return 404. An abandoned final attempt can remain stuck
in `fetching` and return 503; see [card images](card-images.md) for this limitation and refresh
procedure.

API errors use JSON with `message` and a machine-readable `code`. Validation
failures use `INVALID_PAYLOAD` and may include field issues:

```json
{
  "message": "Invalid payload",
  "code": "INVALID_PAYLOAD",
  "context": {
    "validations": [{ "code": "too_small", "path": ["name"], "message": "..." }]
  }
}
```

Common statuses are 400 for validation, 401 for authentication, 404 for missing
resources, and 503 for temporary pricing/image unavailability. Pricing 503 codes
include `PRICING_LOCK_TIMEOUT` and `PRICING_PROVIDER_UNAVAILABLE`; both provide
`Retry-After`. Unexpected errors return 500 with `INTERNAL_SERVER_ERROR`.

The request-ID middleware uses `tcg-request-id`; server-defined API exceptions
also include `Request-Id` in their responses. Use request IDs to correlate events
in [structured logs](logging.md), keeping credentials and user search text out
of logs.

## Collections and complete backups

Authenticated `/app-api/collections` operations manage regular collections and
fixed displays. Collection summaries include the kind and revision. Unfiled is
the system regular collection and is represented by null card membership.

`GET /app-api/collections/{collectionId}?include_layout=false` returns the page
directory without slots. The page route returns only that page's slots, distinct
owned cards, and compact Wishlist previews. Structural editing can fetch the full
layout. `PUT /app-api/collections/{collectionId}/pages/{pageId}/slot` replaces
one position using the current collection revision. A stale revision or insufficient
binder copies returns HTTP 409. Inaccessible resources return HTTP 404.

Binder slots allocate copies. Display slots use quantity zero and can reference
owned cards from any home collection on the account. Displays have one explicit
page, with half-column positions to center cards. A slot can also have a label or
hold a Wishlist printing. Acquisition and newly created CSV entries fill all
matching display slots and select one regular slot. An explicit home selection
takes precedence over the oldest waiting slot. Removing a Wishlist item clears
its waiting references and preserves positions, labels, and fulfilled slots.

Collection export and restore use version 1 JSON. A selected display export
includes its referenced owned cards, regular home dependencies, and referenced
Wishlist printings. Restore merges within the authenticated account and preserves
the home of any already-owned dependency entry. Regular collection layouts and
purchase history remain part of the backup.

### Illustrator metadata and search

Priced cards and owned-card responses include an optional `illustrator` when it
is known. Missing provider metadata leaves the field absent.

Pokémon pricing search accepts `search_by=illustrator`, for example
`GET /app-api/pricing/search?game=pokemon&query=Mitsuhiro%20Arita&search_by=illustrator`.
`search_by` is required: use `card` for card-name/number search. Illustrator search uses the
same language filters and 20-result limit; One Piece rejects this mode.

Owned-card listing accepts repeated `illustrator` parameters, matched exactly
and case-insensitively. Selected names match with OR and combine with the other
collection filters before pagination. `available_illustrators` contains sorted
known names from the authorized game/collection scope, independent of pagination
and other filters. Names come from existing provider caches and normal card
refreshes; cards without known metadata do not match an illustrator selection.
