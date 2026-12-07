# App caching

[TCGCache](Modules/TCGCache) owns cache storage, freshness checks, account
snapshot switching, cursor page retention, bounded memory storage, and keyed
in-flight requests. Features decide when data needs refreshing, what to show
while offline, and which account can access it.

## Storage and requests

- `CacheContainer<Key>` reads, writes, and removes bytes. Missing keys read as
  `nil`. Its `writeValue(_:for:)` and `readValue(_:)` methods infer the JSON type
  from the value or expected result. A backend such as SQLite implements only
  the byte operations. The offline feature owns its SQLite adapter. Keep
  existing keys and formats when replacing a container.
- `AccountSnapshotStore` hashes the authentication namespace and account for
  the filename. Switching accounts changes the write target. Explicit startup
  reads leave it intact. Snapshot files are written atomically, excluded from
  backup, and protected on iOS.
- `CursorPageCache` reuses successful pages by scope and cursor. Refreshing the
  first page replaces that scope's chain. `InFlightRequests` joins matching
  reads and uses request identities so stale completions cannot clear a newer
  request. Callers decide whether a result is still safe to publish.

## Cache catalog

| Owner | Storage and key | Freshness, invalidation, and failure | Tests |
| --- | --- | --- | --- |
| Sets and set checklists | Account JSON in `Sets-v1`, keyed by list scope or checklist scope and cursor | 24 hours, up to 128 pages. Pull to refresh bypasses reuse. A first-page refresh replaces that chain, and collection edits clear the account's pages. Failed fetches are not stored. | `TCGSetsScreenModelTests` |
| Wishlist | Account JSON in `Wishlist-v1`, keyed by filters | Assembled lists are fresh for 15 minutes. Currency changes, saves, and removals can invalidate them. Refresh failure retains the displayed snapshot for retry. | `TCGWishlistScreenModelTests` |
| Online Collection | Account JSON in `OnlineCollection-v1`, with list scopes, summaries, verified card IDs, and prices | Lists, summaries, and verified cards use 15 minutes. Collection changes invalidate affected reads. Startup can read an existing snapshot for a verified account. Price results are scoped to card revision, currency, and UTC day. Retry cooldowns and request batching belong to Collection. | `TCGCardsFeatureTests`, `TCGCollectionsTests`, `TCGAppTests` |
| Card artwork and set logos | Shared memory and `CardArtwork` files keyed by URL digest | Up to 128 decoded images. Temporary artwork expires 24 hours after writing. Collection artwork and set logos use persistent storage. Promotion, background transfers, and Settings deletion are managed by the image loader. Clearing artwork also prevents pending writes from restoring it. | `ImageLoaderTests`, `SetLogoImageTests` |
| Currency | `UserDefaults` JSON under `TCG.currency.rates` and `TCG.currency.preference` | Rates are device-wide and retained when refresh fails. After a successful fetch, the running app skips further fetches on the same local calendar day. The cached preference is checked against the active account and cleared on sign-out. Corrupt data is ignored and logged. | `TCGPreferencesTests` |
| Offline Collection | `OfflineCollection/collection.sqlite` and protected image files keyed by content digest | A user-requested download. Slot 1 is published and slot 2 is pending. ETags drive revalidation. Pending work leaves the published copy available until replacement. A matching device grant controls offline access. Removing the download removes its database and artwork. | `OfflineCollectionTests`, `OfflineCollectionStoreTests` |

The cache keys, directories, and SQLite schema are compatible with data written
before `TCGCache` was introduced. The cache catalog covers app data and image
caches. Search history and view preferences are user state, Keychain credentials
and device grants control access, and background transfer receipts restore
in-flight work.
