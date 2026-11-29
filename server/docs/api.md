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
results are separate. Search and per-card prices are cached per UTC day;
PostgreSQL advisory locks coordinate concurrent misses.

### Catalog search

With the real Scrydex client, interactive Cards queries search locally
across card names, translations, and set names or codes. Every word must match
the same printing. The final word can be a prefix, such as `rom` in `nami rom`.
Exact card numbers and language filters still apply. Pokémon set names made
entirely of digits, such as `151`, can also match the corresponding set.

Both `just release-server` and Devportal package the SQLite catalog pinned in
`server/card-catalog.json`. Release builds verify the checksum, catalog version,
and nonempty set checklists for Pokémon and One Piece before packaging it.
The server opens it read-only before starting. For local real-mode development,
`just dev-server` fetches the same artifact from private GHCR. Catalog searches only call Scrydex for
uncached prices. Catalog updates are explicit operator actions.

To build a new snapshot locally, start from the file staged by
`just fetch-card-catalog` and merge validated printing rows:

```sh
just build-card-catalog --parent server/catalog.sqlite --delta printings.json --output next.sqlite
```

For data unavailable locally, explicitly select provider card IDs or
expansions and set the maximum number of Scrydex requests. For example,
`just build-card-catalog --parent server/catalog.sqlite --game one_piece --expansion PRB01 --request-limit 3 --output next.sqlite`.
The expansion update writes both search entries and the checklist from the same
card pages. It uses the parent catalog's saved expansion record when available.
The request limit includes every card page and any request for missing expansion
metadata. Failed updates leave the parent unchanged. Refresh selected expansions
for routine releases and reserve the full `--sets` scan for rebuilding both games.
Use `--export FILE` to rebuild from an archived catalog export.

Fill rarity gaps for printings in the parent from already-saved prices using
`--rarity-delta FILE`. The input is a JSON array of objects with `game`,
`pricingId`, and `rarity` fields. An authorized read-only PostgreSQL export can
build it from the latest cached Scrydex response for each printing:

```sql
SELECT DISTINCT ON (game, pricing_card_id)
  game, pricing_card_id AS "pricingId", btrim(raw->>'rarity') AS rarity
FROM card_price
WHERE pricing_source = 'scrydex_real'
  AND jsonb_typeof(raw->'rarity') = 'string'
  AND btrim(raw->>'rarity') <> ''
ORDER BY game, pricing_card_id, fetched_at DESC;
```

```sh
just build-card-catalog --parent server/catalog.sqlite --rarity-delta rarities.json --output next.sqlite
```

This command fills only missing values and reports how many it added. It makes
no Scrydex requests unless you also supply an explicit provider scope and budget.

Run `just publish-card-catalog next.sqlite release-2026-11-26` to push
to the private catalog repository and print the new pin. Review the pin
and update `server/card-catalog.json` in Git. The selected release revision
determines the artifact shipped with the server.

#### Publishing from a logged-in Mac terminal

When Docker reports that macOS Keychain access requires user interaction,
run the publisher in the logged-in Terminal app. This also works when the
automation session itself cannot access Docker’s saved GHCR credential.

1. Create an executable temporary `.command` file with a Bash shebang. Have it
   change to the intended worktree, set `umask 077`, and use a `PATH` that contains
   the repo’s Node.js, `just`, and Docker executables.
2. In that file, run `just publish-card-catalog /path/to/catalog.sqlite UNIQUE_TAG`.
   Redirect stdout to `pin.json` and stderr to a publish log. Record the command’s
   exit status in a separate file so the automation session can check it.
3. Launch the file with `open -a Terminal /path/to/publish.command`. Wait for
   exit status zero, then validate the generated JSON and copy it to
   `server/card-catalog.json`.
4. From the same logged-in Terminal environment, run
   `node scripts/stage-card-catalog.ts pinned /path/to/empty-staging-directory`
   to pull and verify the exact artifact the release will use.

Use Docker’s existing registry login. Keep credentials out of the temporary
script and its logs.

### Sets and checklists

Authenticated clients can list expansions with `GET /app-api/sets?game=pokemon`, filter by
`query`, and request only started, incomplete sets with `section=in_progress`.
`GET /app-api/sets/pokemon/me2pt5/cards?filter=missing` returns collector-number slots and
the full set summary. Both responses use `next_cursor` for subsequent pages. Ownership
is calculated across the authenticated account's collections. List and checklist reads
use local catalog metadata. Opening `/app-api/sets/pokemon/me2pt5/cards/1` loads the
available priced printings for that slot.

Refresh the set inventory explicitly, with a request limit, alongside the pinned
search catalog. The operation copies the parent SQLite file before adding the set
inventory. Provider rows without a collector number cannot fill a checklist slot.

```sh
just build-card-catalog --parent server/catalog.sqlite --sets --request-limit 800 --output next.sqlite
```

Set refreshes store the complete Scrydex expansion records in SQLite. To update
these records for existing sets while preserving the card and checklist rows,
fetch only the expansion pages:

```sh
just build-card-catalog --parent server/catalog.sqlite --set-metadata-only --request-limit 20 --output next.sqlite
```

This update requires an expansion record for every existing set. For new sets
and checklists, use the targeted `--game` and `--expansion` update above. A full
`--sets` refresh also fills searchable printings, rarity, and Pokémon illustrator
credits from the card pages it already retrieves.

After verification, publish the resulting artifact and update the pin using the
same procedure as a search catalog refresh.

### Search formats

The app's information button beside the search field explains these formats.
The API accepts the same plain-text input in `query`; it translates input into
provider filters rather than accepting raw Scrydex query syntax. Use `search_by=all`
to include illustrator matches for Pokémon alongside card-name and card-number
matches. `search_by=illustrator` limits Pokémon search to artist matches. Every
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

Authenticated `/app-api/collections` operations create, list, and manage owned
collections. Listing returns summaries without binder pages or slots.
`GET /app-api/collections/{collectionId}` retrieves one selected layout, and
page-card reads query only that page. Layout and page reads use read-only
snapshots without the account write lock. Listing creates Unfiled only when it
is missing. Binder/List selection is local UI state and is
absent from the database, API payloads, and backups.

Unfiled is an immutable system collection; null card membership
means Unfiled. Existing unfiltered card-list and CSV operations remain compatible.

Card, purchase, collection, and binder-page identities are UUIDs. Requests accept
either UUID letter case and normalize it before matching identities. PostgreSQL
stores UUID-backed identities in native UUID columns.

Binder layouts store integer `columns` and `rows` from 1 through 20, ordered pages, and
occupied slots identified by one-based `row` and `column`. Empty pages are real
records and missing slot records mean empty positions. Each slot references an
owned card entry and quantity; aggregate allocations cannot exceed purchases.
Layout updates require the current `revision`; HTTP 409 signals stale state or
insufficient copies. Inaccessible resources return HTTP 404.

`POST /app-api/collections/export` accepts optional `collection_ids` (omit for
all collections) and returns a version-1 JSON backup. The file includes card
purchases and collection membership alongside complete layouts.
`POST /app-api/collections/import-preview` validates it and reports planned
changes without importing. `POST /app-api/collections/import` merges it atomically,
resolves source identities within the authenticated account, maps Unfiled to that
account's system collection, and preserves unrelated cards and collections.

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
