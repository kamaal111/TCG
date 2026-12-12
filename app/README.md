# TCG app

[Back to README](../README.md) · [Release iOS and macOS](release.md)

The native app uses SwiftUI, Observation, and local Swift packages. The app target
currently declares iOS 18.6 and macOS 27 minimums, while the reusable packages declare iOS 18 and
macOS 15 minimums. All packages use Swift tools version 6.4. Use an Xcode toolchain
that supports that version and the configured app SDKs.

## Swift quality

Run `just lint-app` to check spacing around Swift initializers and methods. Each
must be separated from adjacent members by a blank line, including one-line
declarations. Consecutive properties may remain grouped. Keep documentation
comments and attributes attached to their declaration, with the blank line before
that block. Correct missing spacing manually; `just format-app` does not insert it.

Multiline call chains also require each chained call on its own line, including
SwiftUI modifiers following a button's trailing closures. For example, put
`.disabled(...)` and `.accessibilityLabel(...)` on separate lines. Entirely
single-line expressions such as `Text("Page").tag(index)` may remain compact.

SwiftUI `var body: some View` implementations must not contain standalone local
`let` or `var` declarations, including inside nested builder closures. Use computed
properties for values derived from view state, or helpers for calculations that
depend on geometry or closure arguments. Conditional bindings such as `if let`
remain allowed.

The syntax check runs automatically through `just lint`, `just format-check-app`,
`just quality`, and app CI. The checker is provided by
`@kamaal111/kamaal-quality-config` through `pnpm exec kqc swift-lint app`.
Its regression tests are maintained in the shared package.

The shared checker requires `private(set)` whenever a declaration specifies
setter access. It also checks that you assign a switch expression directly when
every branch only assigns to the same target.

The app also runs the local `DefaultArgumentLint` and `OneViewPerFileLint`
checkers. Use `just test-swift-lint` to run their regression tests.

`just format-app` and `just format-check-app` use the installed package's
`swift-format.json` explicitly, keeping formatting consistent across apps.

## Run the app

The default **TCG** scheme connects to your remote API. Configure it once:

```sh
cp app/Configuration/Remote.example.xcconfig app/Configuration/Remote.local.xcconfig
vim app/Configuration/Remote.local.xcconfig
```

Replace the example with your API hostname, without `https://` or a path:

```xcconfig
TCG_API_HOST = api.example.com
```

This private file is ignored by Git. Its hostname becomes an HTTPS URL in the
built app, so it also works when you open the installed app without Xcode.
The URL is part of the installed app; it is not a secret embedded securely.
Missing remote configuration stops the build and explains which file to create.

Open Xcode with `just xcode`, then choose a scheme:

| Scheme | Installed app | Server |
| --- | --- | --- |
| `TCG` | TCG | Your private HTTPS hostname |
| `TCG Local` | TCG Local | `http://localhost:8080` |

Build and run the selected scheme on macOS or iOS. Both apps can be installed
at once and keep separate logins and app data. TCG keeps the existing app identity;
TCG Local starts with a new identity. Sign in again the first time you use the
remote app: old localhost credentials are not reused. Accounts and collections
are not copied between servers.

For local development, start the API with `just dev-server`, then run **TCG Local**
on the Mac or iOS simulator. On a physical iPhone, localhost means the phone itself;
use the remote scheme when taking the app outside. Switching schemes requires
rebuilding, but no configuration edits. Scheme Test actions use local configuration,
so automated tests do not need the private hostname or a running API.

Resolve package dependencies and trust the Swift OpenAPI build plugin if prompted.

The app provides Collection and Search tabs. Collection supports a game filter,
add/edit forms, condition quantities, notes, deletion, and pricing rows. Search
debounces name/number queries of at least two characters within a selected game.
Search history is saved on the device separately for each game. The empty search
shows five recent queries and a full-history link; typing offers matching previous
queries. Reusing a query fetches current prices. Only completed searches that found
cards are saved, with automatic searches recorded at the end of editing. Users can
remove individual entries or clear the selected game's history.

Settings contains card CSV import/export, sign-out confirmation, and app version information; it is an
iOS tab and a separate macOS Settings scene. The macOS Settings command appears
only while signed in.

## App icon artwork

The app target selects `TCG/Assets.xcassets/AppIcon.appiconset` in both
Debug and Release. Keep the iOS and iPadOS `AppIcon-1024.png` square,
fully opaque, and without pre-rounded corners; the system applies its mask.
Only macOS entries use the `AppIcon-macOS-*.png` renditions, which include
rounded corners and transparent padding. Do not share the macOS renditions
with the iOS entry when updating the artwork.

## Card CSV backups

In Settings, choose **Export Cards** to save the complete collection, including all
games and sets regardless of Collection filters. Export does not fetch market
prices or backfill purchase costs. It works independently of pricing providers.

Choose **Import Cards**, then **Download CSV Template** to save a headers-only
UTF-8 CSV before entering your cards, or **Choose File…** to open a previous
export. Every file opens a review before anything is saved. Edit card details and
purchases, correct readable invalid rows, or remove cards. The review shows the
source row, column, value, and suggested correction for each issue. Invalid rows
are excluded until corrected; you can import the remaining valid purchases.
Broken CSV structure or missing columns requires fixing and choosing the file
again. Errors during submission retain the review for a safe retry.

Each row represents a purchase batch. Repeat the card metadata and use the same
`id` for all purchases belonging to one card. Separate card IDs remain separate
entries, even when the card names and numbers match.

| Columns | Accepted values |
| --- | --- |
| `id` | UUID; required and shared by the card’s purchase rows |
| `game` | `one_piece` or `pokemon` |
| `name`, `set_name`, `card_number` | Required; maximum 200, 200, and 50 characters |
| `notes` | Optional; maximum 2000 characters |
| `created_at`, `updated_at` | ISO 8601 timestamps; blank uses import time |
| `purchase_id` | UUID identifying a purchase row; blank generates one |
| `condition` | `mint`, `near_mint`, `excellent`, `good`, `played`, or `damaged` |
| `quantity` | Whole number from 1 to 999; total per condition cannot exceed 999 |
| `purchase_price`, `currency` | Both blank, or a nonnegative decimal with up to six decimal places and a supported ECB currency code, such as `EUR`, `USD`, or `JPY` |
| `automatic_price_date` | Optional real date in `YYYY-MM-DD` format, requiring a purchase price |

Keep every template column. Use commas as separators and double quotes around
values containing commas, quotes, or line breaks. Double any quote inside a
quoted value. Blank lines are ignored. A headers-only file contains no cards.

Import adds new cards and replaces changed cards whose IDs belong to your
account, including their complete purchase history. Purchases absent from the
CSV are removed from those cards; unchanged cards are skipped. CSV timestamps
are restored even when the backup is older than the current card. Cards absent
from the CSV remain in your collection. You can transfer a backup to another
account: each receiving account gets its own internal card and purchase IDs,
while the source card ID is retained for repeat-import matching and later
exports. Importing never changes another account’s cards. Purchase costs,
timestamps, notes, and automatic-pricing provenance are preserved; market
prices, images, and provider links are not part of the backup.

The completion report distinguishes new, updated, and unchanged cards, excluded
purchase rows, and cards removed during review. If saving succeeds but refreshing
fails, retry the collection refresh without importing again.

## Packages and state

See the [Swift ownership guide](../docs/architecture/swift.md) for target boundaries, [screen patterns](../docs/architecture/design-system.md) for shared interactions and [the feature playbook](../docs/architecture/feature-playbook.md) for production examples.

| Package / target | Responsibility |
| --- | --- |
| `TCGApp` | `TCGScene`, navigation, shared feature objects, and KamaalAuth injection |
| `TCGDomain` and `TCGContracts` | Shared values and transport-independent capabilities |
| `TCGListCore` | Request identity, list sessions and cursor reads |
| `TCGFeatureUI` | Card-specific sorting and filtering controls |
| `TCGOfflineStorage` | SQLite storage, image files and offline access grants |
| `TCGCardsCore` and `TCGCollectionsCore` | Card operations, validation, CSV processing, collection preferences and binder rules |
| `TCGWishlist` and `TCGWishlistCore` | Wishlist screens, account snapshots and mutations |
| `TCGSearchCore` | Search results, request lifecycle and history |
| `TCGFeatures` / `TCGCards` | Collection state, validation, card forms, and collection screens |
| `TCGFeatures` / `TCGSearch` | Search presentation, scheduling, and priced-card rows |
| `TCGFeatures` / `TCGSettings` | Sign out and version display |
| `TCGFeatures` / `TCGSnapshotTesting` | Shared screen snapshot assertions for tests |
| `TCGClient` | Auth integration, typed collection/pricing clients, models, payloads, errors, and preview clients |
| `TCGDesignSystem` | Shared controls, toasts, and card image loading/rendering |
| `TCGModels` | Localized game model bridging app and client enums |
| `TCGUtils` | Keychain and expiring-value utilities |
| `TCGCache` | Shared cache storage, freshness, and request handling |

Observable feature objects own data and operations; screen models own UI state
such as form presentation, filters, toast lifetimes, and search tasks. Feature
environment modifiers supply the objects to screens. KamaalAuth owns the auth
UI/state and credential lifecycle. Production credentials use a Keychain-backed
store; preview clients use in-memory state and do not touch the network or Keychain.

See the [app cache catalog](CACHING.md) for cache ownership,
storage, and lifecycle. Preview image dependencies keep snapshot rendering
independent of network timing.

## Adding a list sort or filter

Sets, All Cards, and Wishlist use the registered option controls in
`TCGSortFilterControls`. Declare a sort by its field key and two localized
direction labels, or declare a typed flag or choices key with localized labels.
Bind the control to the list's `ListOptions`. Map the selection to the endpoint's
named query parameter in the client. Include the selection in the request and
cache identity. Regenerate OpenAPI when adding a public query parameter.

Register the same key with the server rule. Sets uses
`server/src/sets/list-options.ts` for ownership filters and sort rules. All Cards
and Wishlist declare their supported keys in
`server/src/cards/schemas/list-filters.ts` and share the SQL handlers in
`server/src/persistence/postgres/card-list-filters.ts` and
`server/src/persistence/postgres/search-sort.ts`. SQL sort rules that can
return an empty or specially formatted value can declare a cursor validator.
Verify the rule through the endpoint, including a continuation when it changes
the result order or membership.

## API contract and server URL

The client contract is
[openapi.yaml](Modules/TCGClient/Sources/TCGClient/openapi.yaml), with generator
configuration next to it. The OpenAPI build plugin generates client/types at
build time; handwritten adapters expose `TCGClient.auth`, `.cards`, and `.pricing`.

`TCGClient.default()` resolves its URL with the generated `Servers.Server1.url()`.
The committed YAML uses `http://localhost:8080`. There is no runtime URL setting
in the app, and changing the root `.env` does not change an already built client.

For endpoint changes, edit the server routes and schemas, then run from the root:

```sh
just download-spec
just check-spec
```

Rebuild in Xcode to regenerate Swift types, extend the corresponding client
adapter, and add focused client transport tests. The repository-local
[TCG client endpoint skill](../.agents/skills/tcg-client-endpoint/SKILL.md)
describes the full endpoint workflow. Auth response header conformances are kept
in `AuthTokenHeaders+Generated.swift` and must stay aligned with the generated
operations when authentication responses change.

For a temporary non-default development host, edit the YAML's `servers` URL
locally and rebuild. This local override will fail `just check-spec`; restore it
before committing. `just download-spec` always writes the canonical localhost
URL. A physical iPhone needs a reachable address for the Mac/server, and
`BETTER_AUTH_URL` and `PUBLIC_BASE_URL` must also be reachable for auth and image
links. Local HTTP/network access must satisfy the device's app networking policy.

The client uses a session-token middleware for `/auth/token` and an authorization
middleware for normal JWT requests. `AuthTokenIssuer` and `TCGAuthRequestHooks`
bridge the generated operations to KamaalAuth. See the
[API authentication guide](../server/docs/api.md#authentication) for the headers.

## Previews and tests

Use the existing preview clients and feature preview factories for stable screen
data and controlled error states. Tests cover auth/client transport mapping,
feature operations, form validation, settings version formatting, utilities,
image loading, and screen/image snapshots. Both shared Xcode schemes use
`TCG.xctestplan` for full app testing. The focused snapshot recipes select
`TCG Snapshots macOS.xctestplan` or `TCG Snapshots iOS.xctestplan`, which are
also available from Xcode’s Product > Test Plan menu. Import `TCGTestUtils`
and tag suites with `.snapshot` for both plans or `.snapshotIOSOnly` for iOS.

Run from the repository root:

```sh
just quality-app
just test-app-macos
just test-app-ios
just test-snapshots-macos
just test-snapshots-ios
just ready-app          # required final aggregate for app-only code changes
```

App test and snapshot recipes require [xcbeautify](https://github.com/cpisciotta/xcbeautify).
Run `just bootstrap` (or `just install-xcbeautify`) with Homebrew available.
The separate installer preserves an existing xcbeautify installation; otherwise
it runs `brew install xcbeautify`. Ruby and RubyGems are not required.

Both local and CI logs display formatted build tasks and named test results.
CI uses the GitHub Actions renderer; local commands use the terminal renderer.
The root Vitest suite checks both renderers against representative build,
Swift Testing, and XCTest output when xcbeautify is installed. It runs in app CI
and `just ready-app`. If an older installation fails this compatibility
check, run `brew upgrade xcbeautify`. The check is validated with xcbeautify 3.2.1.
Newer Swift Testing aggregate lines containing “in 3 suites” are not parsed by
that version; the iOS job summary still reports totals from the raw stream.

Recipes display formatted output and retain raw stdout/stderr under
`.build/xcode-logs/`, replacing the log for that recipe on its next run. Set
`TCG_XCODE_LOG_DIR` to choose another directory, or use
`TCG_XCODE_RAW_OUTPUT=1 just test-app-macos` to troubleshoot with raw output.
CI uploads `macos-xcode-logs` and `ios-xcode-logs` artifacts on failure for seven
days. The iOS supervisor inspects raw output before the outer runner formats it,
preserving its watchdogs and completed-test checks.

Use the iOS recipes rather than invoking simulator tests directly; the wrapper
serializes shared simulator access. Automation agents must run them outside a
filesystem sandbox. Inspect destinations with `just app-destinations` and set
`TCG_APP_IOS_TEST_DESTINATION` when the local default is unavailable. CI uses
`iPhone 17` on iOS 27.0 and Xcode 27.2 on the `xcode-27` runner.
Before executing iOS tests, both local and CI recipes set the selected
simulator's system text size to Large. Native toolbar symbols can use that
setting independently of the snapshot view's traits. The test wrapper restores
the previous size after the run, including on failure. Select the simulator
by its ID or by its name and exact iOS version.

GitHub Actions skips the local simulator lock. Its iOS snapshot step uses
`scripts/run-ios-snapshots-ci.ts` to supervise the recipe in a separate process
group. Cancellation allows two seconds for a graceful stop before killing
remaining build and test processes; termination or repeated cancellation
escalates immediately. Simulator shutdown has a separate two-second deadline
on success, failure, and cancellation. These limits apply only to CI's isolated
runner. Cancelled runs skip snapshot artifact collection; ordinary failures
still upload results. Cleanup timestamps help distinguish test cleanup delays
from an unresponsive hosted runner or a stalled action post step.

CI allows up to ten minutes from launching the test phase until the first test
starts. This is a fixed startup deadline: output cannot extend it. Set
`TCG_IOS_SNAPSHOT_STARTUP_TIMEOUT_SECONDS` to a positive integer to tune it.
After tests begin, or while building, three minutes without output fails with
exit code 124 and the same bounded cleanup. Each stdout or stderr chunk resets
this inactivity deadline. Set `TCG_IOS_SNAPSHOT_IDLE_TIMEOUT_SECONDS` to a
positive integer to tune it. Startup duration and the timeout phase appear in
the CI summary. An exit-zero test process must report at least one completed
test; empty runs fail instead of passing the snapshot check.
Verbose Xcode failure diagnostics are disabled in CI to avoid lengthy
simulator diagnostic collection; snapshot images and result bundles remain
available for ordinary test failures. Local test recipes are unchanged.

CI sets `TCG_IOS_SNAPSHOT_SIMULATOR` to the same device as its test destination
and builds snapshot test products before starting the simulator. It then waits
for `simctl bootstatus -b` and runs `test-without-building` directly from the
generated `.xctestrun` manifest, which carries the iOS snapshot plan’s test
selection and avoids a second project/package resolution.
Each staged CI run builds into a fresh temporary DerivedData directory and
requires exactly one TCG iOS Simulator manifest before booting. The supervisor
passes its absolute path through `TCG_APP_IOS_XCTESTRUN`; without that variable,
`just test-built-snapshots-ios` selects the iOS snapshot plan by scheme.
Boot has a fixed deadline equal to `TCG_IOS_SNAPSHOT_IDLE_TIMEOUT_SECONDS`, even if it keeps reporting
progress. Boot failure skips tests and still shuts down the simulator.
CI builds only the destination's active architecture with at most two build
operations and disables parallel test runners, avoiding simulator clones.

Snapshots live under each suite's `__Snapshots__` directory. Review both actual
and reference images before recording new baselines. See
[snapshot failure handling](../docs/development.md#snapshot-failures) and the
[repository snapshot skill](../.agents/skills/swift-snapshot-testing/SKILL.md).

Filter model tests cover exact selection and persistence behavior; screen
snapshots retain representative selected-filter layouts in light and dark.
The collection game/set and search set accessibility-size snapshots run on iOS
only: their macOS references were identical to the standard-text snapshots.

## Localization coverage

### Search help Markdown

Edit the search help sections in
`Modules/TCGFeatures/Sources/TCGSearchHelp/Resources/`. Each section is listed
as an embedded resource in the package manifest and referenced through its
generated Swift symbol in `TCGSearchHelpDocument`. The app assembles the sections
for each search context from embedded bytes on macOS and iOS.

The Markdown is currently English. Use distinct filenames for future
translations and select the language in the document composer. The help title
and dismissal button use the design system’s string catalog.

### String catalogs

CI runs `just check-localizations-macos` after the macOS tests and
`just check-localizations-ios` after the iOS snapshots. `just ready-app` runs both
checks too. The checks compare the Swift compiler's `.stringsdata` output with
the committed catalogs in each source module. A missing catalog, missing key, or
missing compiler extraction fails the check with the affected path. When a
non-source language appears in an app catalog, every extracted translatable key
must have a completed translation in that language, including plural variants.
English source keys can use their normal catalog fallback values.

When the build uses an explicit `OBJROOT`, pass it to the checker to avoid another
Xcode build-settings query:

```sh
just check-localizations-ios --build-root /tmp/tcg-ios-intermediates --configuration DebugLocal-iphonesimulator
```

Both options are required together and must describe the current build's compiler
output. The default invocation continues to discover those settings through Xcode.
CI supplies its iOS intermediate directory directly and reports localization time
alongside snapshot duration, Swift dependency cache status, time to first test,
and completed test count in the job summary. Swift package downloads are cached
separately from build products and simulator state.

Use localized SwiftUI APIs or `String(localized:)` for user-facing text. Select
the package's `.module` bundle when looking up its catalog. Keep game-dependent
text as explicit `LocalizedStringKey` values so the compiler extracts both
branches; use `Text(verbatim:)` for literal search examples. The check covers
compiler-extracted localization keys: it cannot infer whether an arbitrary
runtime `String` should have been localized or verify the selected bundle.

Manage catalogs through Xcode's String Catalog editor or `xcrun xcstringstool
sync`, using the target's compiler-generated `.stringsdata` files from both
macOS and iOS. Create a catalog in a new module before syncing its strings.
Run the matching platform tests before a standalone coverage check so extraction
reflects the current source. CI checks both platforms to cover conditional text
such as iOS sheet buttons. Checker regression tests run with
`just test-scripts` and need Node.js (using the repository's `.node-version`) and installed
pnpm dependencies. They use Vitest and also run in the Linux devcontainer without Xcode.

## Preferred currency

Choose **Preferred currency** once in Settings. It is saved to your account and
applies across Collection, Search, card details, and purchase totals on both
platforms. Before an explicit selection, the app saves a supported device-region
currency or falls back to USD through the central currency policy.

New purchases default to that currency. Their currency picker remains adjustable
when buying abroad. Editing an existing purchase preserves its original amount
and currency; changing the display preference never rewrites purchase history.

Conversions use the latest collected ECB snapshot, including for older purchases.
Collection, Search, and details use server-computed display prices. The app
only converts amounts locally in purchase forms, using cached rates when offline.
When the server cannot convert a currency pair, it returns the original amount
and currency with an explicit **Conversion unavailable** indicator. Preference
changes clear displayed prices, refetch them, and discard responses from the old
preference; a failed refresh never restores old-currency prices. Import/export retains original amounts and accepts the same
supported currencies as purchase entry.

### Currency diagnostics

In Xcode's console or macOS Console, filter the app process by `TCGPreferences` and
`TCGPreferencesClientImpl` and include informational messages. Debug builds also
record skipped refreshes, cancelled requests, and discarded late responses.
These diagnostics use named KamaalLogger fields. Private fields are visible
in Settings → App Logs in Debug builds.

- `currency.preference.applied` confirms the currency applied by the app; its
  source is `cache`, `initialize`, or `save`.
- `currency.rates.applied` identifies `cache` or `network`, the snapshot date,
  and the number of rates. A snapshot date is not necessarily today's date.
- `currency.request.failed` identifies the operation, safe failure reason, and
  HTTP status when known. Cancellation is a debug event instead of a failure.
- `currency.preference.retained` and `currency.rates.retained` explain how the
  app continued after a failed request, including whether cached rates exist.
- `currency.cache.rejected` and `currency.cache.write_failed` identify cache
  problems without including cached content. `currency.session.cleared` confirms
  preference state was reset on sign-out.

For manual testing in Debug, save GBP and open Settings → App Logs. Look for
`currency.preference.applied` with `source` set to `save` and `currency` set to
`GBP`. Relaunch with a rate snapshot cached, then make the rate endpoint
unavailable. Look for `source` set to `cache` followed by
`currency.rates.retained` with `cache_status=available`. Without cached rates,
expect `cache_status=missing` for purchase-form conversion. Display-price
conversion is logged on the server as `forex.display.completed`, with the target
currency, snapshot date, and fallback count; fallbacks are warnings.

Request IDs remain a server concern. App logs do not generate, send, or carry
them. Server request and domain logs use the existing `tcg-request-id` convention;
see [server logging](../server/docs/logging.md#currency-workflows).
Logs establish workflow state, while visual formatting still needs UI review.

## Collections and binders

UUID-backed card, purchase, collection, and page identities use `UUID` throughout
the Swift models and state. String conversion happens at HTTP, CSV, and local
preference boundaries. Malformed UUIDs in API responses are rejected.

Collections use the iPhone collection menu or the Mac sidebar. The last open
collection or All cards is remembered locally for each signed-in account.
All cards searches across every collection by card name, set name, or card
number, using server-side filtering and pagination. Unfiled is hidden from
collection navigation but remains the destination for existing entries and cards
without a named collection. Deleting a named collection moves its entries to
Unfiled without removing purchase history.

List or Binder is remembered locally for each collection and signed-in account,
including after restarting the app. Switching is immediate and makes no update request. The choice is not stored
in the database or backups. Page dimensions have independent Columns and Rows
fields: 1 × 4 is one column and four rows. Resizing previews retained
positions and overflow pages before saving. Empty pages and slots are preserved;
switching to List keeps the binder arrangement. When two pages fit at the
current zoom, Binder shows them side by side; narrower windows or larger zoom
show one page. Navigation advances by the visible spread, and the page picker
can focus either page for deletion. Only visible populated pages request card
data.

A slot allocates copies from one owned entry. Four copies can occupy one slot
with quantity three and another with quantity one. Choose an empty slot to place
unassigned copies directly in the searchable image picker, or add an empty page,
while browsing. In the picker, **Add more** lists owned cards without a named collection.
Choices load as you scroll, and search covers the whole collection.
Choosing one and saving moves its entire entry into this collection and places the
chosen quantity in the tapped slot; remaining copies stay unplaced. Cancelling
leaves both membership and placement unchanged. Edit collection is reserved for
arranging occupied slots, removing pages, changing dimensions, renaming, and deleting the collection. Reducing ownership trims
later slots and reports the adjustment. Moving
an entry to another collection clears its old placements.

Create a Display from New collection and choose Square, Diamond, or Custom.
Displays can use the same owned entry in several layouts without changing its
home or copy count. Use Edit layout to define or move positions. Both displays
and regular binders can label positions or show Wishlist artwork in grey.
Acquiring a printing fills its display slots and one regular binder slot.
Removing an item from Wishlist clears positions that are still waiting for it.

Settings → Collections and layouts exports version 1 JSON backups with layouts,
owned cards, purchases, and any Wishlist items referenced by the exported slots.
Repeated imports merge source identities. CSV remains available for owned card
data and can fill Wishlist slots when it imports a new card.


## Mintomo Devportal

Open the private Tailscale HTTPS URL printed by `just install-devportal-agent`
to review and run releases from your browser. See
[Devportal setup and operation](../devportal/README.md).
