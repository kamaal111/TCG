import Foundation
import KamaalLogger

struct TCGAppLog: Identifiable, Equatable {
    struct ID: Hashable {
        fileprivate let entry: EntryKey
        fileprivate let occurrence: Int
    }

    fileprivate struct EntryKey: Hashable {
        let source: String
        let level: LogLevels
        let message: String
        let timestamp: Date
        let fields: [Field]
    }

    struct Field: Hashable {
        let key: String?
        let value: String
    }

    enum Disclosure: Equatable {
        case redacted
        case unredacted

        static var appBuild: Self {
            #if DEBUG
                .unredacted
            #else
                .redacted
            #endif
        }
    }

    let id: ID
    let source: String
    let level: LogLevels
    let message: String
    let timestamp: Date

    let fields: [Field]

    var summaryContext: String? {
        value(for: "operation") ?? value(for: "source")
    }

    func value(for key: String) -> String? {
        fields.first { $0.key == key }?.value
    }

    // Dependency and unreviewed messages can contain raw credentials or account data.
    private static let releaseSources: Set<String> = [
        "TCGCurrencyClientImpl", "TCGCurrency", "TCGCardsClientImpl", "TCGSearchHistoryStore",
    ]

    private static let releaseEvents: [String: Set<String>] = [
        "URLSessionCardImageLoader": [
            "artwork.download.waiting", "artwork.download.retrying", "artwork.download.completed",
            "Card image load failed", "Could not retain background artwork", "Could not save downloaded card artwork",
            "Could not retain collection card artwork", "Could not remove expired card artwork",
        ],
        "RequestDiagnosticsMiddleware": [
            "api.request.started", "api.request.waiting", "api.request.response",
            "api.request.failed", "api.request.cancelled",
        ],
        "TCGCards": [
            "collection.load.started", "collection.load.completed", "collection.load.retained",
            "collection.load.failed", "collection.load.cancelled", "Couldn't load the card collection.",
            "The collection page returned an invalid pagination cursor.", "cards.mutation.failed",
            "cards.mutation.partial", "cards.mutation.completed", "cards.import.started", "cards.import.accepted",
            "cards.import.failed", "cards.import.refresh_cancelled", "cards.import.refreshed",
            "cards.import.refresh_failed",
        ],
        "TCGCollections": [
            "collections.mutation.completed", "collections.mutation.failed", "collection.page.started",
            "collection.page.completed", "collection.page.failed", "collection.page.cancelled",
            "collection.import.started", "collection.import.accepted", "collection.import.failed",
            "collection.import.cancelled", "collection.import.refresh_skipped", "collection.import.summaries_refreshed",
            "collection.import.refresh_failed",
        ],
        "TCGSearch": [
            "pricing.search.started", "pricing.search.completed", "Card pricing search failed",
            "Cancelled a superseded card pricing search",
        ],
        "TCGSets": [
            "sets.page.started", "sets.page.applied", "sets.page.failed", "sets.page.cancelled", "sets.page.reused",
        ],
        "OfflineCollectionHost": ["network.path.changed", "startup.session.resolved"],
        "StartupCollection": [
            "startup.unlock.started", "startup.unlock.completed", "startup.unlock.unavailable",
            "startup.unlock.failed", "startup.unlock.cancelled",
        ],
        "OfflineCollection": [
            "offline.sync.started", "offline.sync.completed", "offline.sync.failed", "offline.sync.cancelled",
            "offline.sync.manifest_checked", "offline.sync.records_committed", "offline.sync.artwork_checked",
            "offline.sync.retrying", "offline.sync.skipped", "offline.sync.preparation_failed",
        ],
        "TCGWishlist": [
            "wishlist.load.started", "wishlist.load.completed", "wishlist.load.failed", "wishlist.load.cancelled",
            "wishlist.mutation.started", "wishlist.mutation.completed", "wishlist.mutation.failed",
            "wishlist.mutation.cancelled",
        ],
    ]

    private static func isReleaseVisible(_ log: HoldedLog) -> Bool {
        guard let events = releaseEvents[log.label] else { return releaseSources.contains(log.label) }
        return events.contains(log.message)
    }

    static func recent(in logs: [HoldedLog], disclosure: Disclosure) -> [Self] {
        var occurrences: [EntryKey: Int] = [:]
        let newestFirst = logs.reversed()
        return newestFirst.compactMap { log in
            let includesPrivate = disclosure == .unredacted
            guard includesPrivate || isReleaseVisible(log) else { return nil }
            let visible = log.fields(includingPrivate: includesPrivate)
            let fields = visible.map { Field(key: $0.name, value: $0.value.displayText) }
            let key = EntryKey(
                source: log.label,
                level: log.level,
                message: log.message,
                timestamp: log.timestamp,
                fields: fields
            )
            let occurrence = occurrences[key, default: 0]
            occurrences[key] = occurrence + 1
            return Self(
                id: .init(entry: key, occurrence: occurrence),
                source: log.label,
                level: log.level,
                message: log.message,
                timestamp: log.timestamp,
                fields: [Field(key: nil, value: log.message)] + fields
            )
        }
    }
}
