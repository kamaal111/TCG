import Foundation
import KamaalLogger

public enum TCGLogging {
    public static let capacity = 100

    public static let holder = makeHolder(
        file: URL.applicationSupportDirectory.appending(path: "AppLogs/history.json")
    )

    public static func logger<Category>(from type: Category.Type) -> KamaalLogger {
        KamaalLogger(from: type, holder: holder)
    }

    public static func logger(label: String) -> KamaalLogger {
        KamaalLogger(label: label, holder: holder)
    }

    static func makeHolder(file: URL) -> LogHolder {
        LogHolder(
            max: capacity,
            persistence: LogPersistence(fileURL: file) { entry in
                isApproved(entry) ? entry : nil
            }
        )
    }

    // Dependency and unreviewed messages can contain raw credentials or account data.
    private static let releaseSources: Set<String> = [
        "TCGPreferencesClientImpl",
        "TCGPreferences",
        "TCGCurrencyClientImpl",
        "TCGCurrency",
        "TCGCardsClientImpl",
        "TCGSearchHistoryStore",
    ]

    private static let releaseEvents: [String: Set<String>] = [
        "URLSessionCardImageLoader": [
            "artwork.download.waiting",
            "artwork.download.retrying",
            "artwork.download.completed",
            "Card image load failed",
            "Could not retain background artwork",
            "Could not save downloaded card artwork",
            "Could not retain collection card artwork",
            "Could not remove expired card artwork",
        ],
        "RequestDiagnosticsMiddleware": [
            "api.request.started",
            "api.request.waiting",
            "api.request.response",
            "api.request.failed",
            "api.request.cancelled",
        ],
        "TCGCards": [
            "collection.load.started",
            "collection.load.completed",
            "collection.load.retained",
            "collection.load.failed",
            "collection.load.cancelled",
            "Couldn't load the card collection.",
            "The collection page returned an invalid pagination cursor.",
            "cards.mutation.failed",
            "cards.mutation.partial",
            "cards.mutation.completed",
            "cards.import.started",
            "cards.import.accepted",
            "cards.import.failed",
            "cards.import.refresh_cancelled",
            "cards.import.refreshed",
            "cards.import.refresh_failed",
        ],
        "TCGCollections": [
            "collections.mutation.completed",
            "collections.mutation.failed",
            "collection.page.started",
            "collection.page.completed",
            "collection.page.failed",
            "collection.page.cancelled",
            "collection.import.started",
            "collection.import.accepted",
            "collection.import.failed",
            "collection.import.cancelled",
            "collection.import.refresh_skipped",
            "collection.import.summaries_refreshed",
            "collection.import.refresh_failed",
        ],
        "TCGSearch": [
            "pricing.search.started",
            "pricing.search.completed",
            "Card pricing search failed",
            "Cancelled a superseded card pricing search",
        ],
        "TCGSets": [
            "sets.page.started",
            "sets.page.applied",
            "sets.page.failed",
            "sets.page.cancelled",
            "sets.page.reused",
        ],
        "OfflineCollectionHost": ["network.path.changed", "startup.session.resolved"],
        "StartupCollection": [
            "startup.unlock.started",
            "startup.unlock.completed",
            "startup.unlock.unavailable",
            "startup.unlock.failed",
            "startup.unlock.cancelled",
        ],
        "OfflineCollection": [
            "offline.sync.started",
            "offline.sync.completed",
            "offline.sync.failed",
            "offline.sync.cancelled",
            "offline.sync.manifest_checked",
            "offline.sync.records_committed",
            "offline.sync.artwork_checked",
            "offline.sync.retrying",
            "offline.sync.skipped",
            "offline.sync.preparation_failed",
        ],
        "TCGWishlist": [
            "wishlist.load.started",
            "wishlist.load.completed",
            "wishlist.load.failed",
            "wishlist.load.cancelled",
            "wishlist.mutation.started",
            "wishlist.mutation.completed",
            "wishlist.mutation.failed",
            "wishlist.mutation.cancelled",
        ],
    ]

    public static func isApproved(_ log: HoldedLog) -> Bool {
        guard let events = releaseEvents[log.label] else { return releaseSources.contains(log.label) }
        return events.contains(log.message)
    }
}
