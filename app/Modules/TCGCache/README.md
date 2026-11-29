# TCGCache

Swift cache primitives for macOS 15 and iOS 18 or later. This package uses
Swift 6.4 and has no package dependencies.

## Store typed values

A container operates on bytes. Import `TCGCache` to read and write JSON values
through the same container. Swift infers the type from the value you write or the
result you expect.

```swift
import Foundation
import TCGCache

struct Feed: Codable {
    let headlines: [String]
}

let cache = DefaultsCacheContainer(defaults: .standard)
try cache.writeValue(Feed(headlines: ["New release"]), for: "feed")

let saved: Feed? = try cache.readValue("feed")
```

For a custom backend, conform to `CacheContainer` and implement byte reads,
writes, and removals. Choose the key type that suits the backend. Missing reads
return `nil` and missing removals succeed. JSON coding errors and backend
failures are returned to the caller.

## Cache behaviors

- `AccountSnapshotStore` stores JSON snapshots in a directory and namespace
  supplied by the caller. Account switches update the write target. Explicit
  startup reads leave that target intact.
- `CursorPageCache` stores pages by scope and optional cursor. Supply the
  lifetime, capacity, error values, and fetch operation for the feature.
- `BoundedMemoryCache` keeps a limited number of values and can expire them by
  timestamp.
- `InFlightRequests` joins reads by key and supports replacement and scoped
  cancellation. Check the request identity before publishing a result that
  could have been superseded.

Account snapshot state, cursor pages, and in-flight requests are isolated to the
main actor. Container operations are synchronous. Choose the executor according
to the backend's I/O needs.

Run the package's tests with `swift test`.
