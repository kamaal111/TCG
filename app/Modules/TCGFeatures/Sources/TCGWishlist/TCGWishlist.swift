import Foundation
import KamaalLogger
import Observation
import SwiftUI
import TCGCache
import TCGClient
import TCGDesignSystem
import TCGListSupport
import TCGUtils

@MainActor
@Observable
public final class TCGWishlist {
    package struct Snapshot: Codable {
        let query: String?
        let game: ClientCardGame?
        let setNames: Set<String>?
        let illustrators: Set<String>?
        let rarity: CardFilterSelection?
        let sort: CardListSort?
        package let availableSetNames: Set<String>?
        package let availableIllustrators: Set<String>?
        package let availableRarities: Set<String>?
        package var entries: [PricedCard]
        package let pagination: TCGCollectionCursor
        package var checkedAt: Date?
        package let currency: Currency?
        package var version: UUID

        package init(
            filters: CardListFilters,
            availableSetNames: Set<String>?,
            availableIllustrators: Set<String>?,
            availableRarities: Set<String>?,
            entries: [PricedCard],
            pagination: TCGCollectionCursor,
            checkedAt: Date?,
            currency: Currency?,
            version: UUID
        ) {
            query = filters.query
            game = filters.game
            setNames = filters.setNames
            illustrators = filters.illustrators
            rarity = filters.rarity
            sort = filters.sort
            self.availableSetNames = availableSetNames
            self.availableIllustrators = availableIllustrators
            self.availableRarities = availableRarities
            self.entries = entries
            self.pagination = pagination
            self.checkedAt = checkedAt
            self.currency = currency
            self.version = version
        }

        var filters: CardListFilters {
            .init(
                game: game,
                setNames: setNames ?? [],
                illustrators: illustrators ?? [],
                query: query,
                rarity: rarity,
                sort: sort,
                tagID: nil
            )
        }
    }

    package struct ReadContext: Equatable {
        let session: UUID
        let revision: UUID
    }

    private let client: TCGWishlistClient
    private let cache: AccountSnapshotCache<Snapshot>
    package let now: () -> Date
    package let logger: KamaalLogger

    @ObservationIgnored private var session = UUID()
    @ObservationIgnored private var snapshots: [Snapshot] = []
    package private(set) var revision = UUID()

    public convenience init(client: TCGWishlistClient, accountID: (() -> String?)?) {
        self.init(
            client: client,
            accountID: accountID,
            cacheRoot: .cachesDirectory.appending(path: "Wishlist-v1", directoryHint: .isDirectory),
            now: { .now }
        )
    }

    package convenience init(
        client: TCGWishlistClient,
        accountID: (() -> String?)?,
        cacheRoot: URL,
        now: @escaping () -> Date
    ) {
        self.init(
            client: client,
            accountID: accountID,
            cacheRoot: cacheRoot,
            now: now,
            logger: TCGLogging.logger(from: TCGWishlist.self)
        )
    }

    package init(
        client: TCGWishlistClient,
        accountID: (() -> String?)?,
        cacheRoot: URL,
        now: @escaping () -> Date,
        logger: KamaalLogger
    ) {
        self.logger = logger
        self.client = client
        self.now = now
        cache = AccountSnapshotCache(
            accountID: accountID,
            root: cacheRoot,
            namespace: TCGClient.authenticationStorageNamespace
        )
    }

    public func updateAccount() {
        guard let snapshots = cache.updateAccount() else { return }
        session = UUID()
        self.snapshots = snapshots
    }

    package func readContextAfterAccountSync() -> ReadContext? {
        updateAccount()
        guard cache.canLoad else { return nil }
        return ReadContext(session: session, revision: revision)
    }

    package func snapshot(for filters: CardListFilters) -> Snapshot? {
        snapshots.first { $0.filters == filters }
    }

    package func cachedRowsBeforeApplyingRarity(for filters: CardListFilters) -> [PricedCard] {
        guard let rarity = filters.rarity else { return [] }
        let base = CardListFilters(
            game: filters.game,
            setNames: filters.setNames,
            illustrators: filters.illustrators,
            query: filters.query,
            rarity: nil,
            sort: filters.sort,
            tagID: nil
        )
        guard let cached = snapshot(for: base) else { return [] }
        return cached.entries.filter { rarity.matches($0.rarity) }
    }

    package func saveSnapshot(_ snapshot: Snapshot, replacing version: UUID?) -> Bool {
        guard cache.isPersistent, self.snapshot(for: snapshot.filters)?.version == version else { return false }
        CachedListLoad.store(snapshot, in: &snapshots, keyedBy: \.filters, keeping: .unfiltered)
        cache.write(snapshots)
        return true
    }

    package func clearSnapshots() {
        snapshots = []
        cache.write(snapshots)
    }

    package func page(_ request: WishlistListQuery) async -> Result<WishlistPage, WishlistError> {
        await client.list(request)
    }

    package func save(pricedCardID: String) async -> Result<Void, WishlistError> {
        await mutate(operation: "wishlist.save", removing: nil) {
            await client.save(.init(pricedCardID: pricedCardID))
        }
    }

    package func remove(printingKey: String) async -> Result<Void, WishlistError> {
        await mutate(operation: "wishlist.remove", removing: printingKey) {
            await client.remove(printingKey: printingKey)
        }
    }

    private func mutate(
        operation: String,
        removing printingKey: String?,
        request: () async -> Result<Void, WishlistError>
    ) async -> Result<Void, WishlistError> {
        let fields: [LogField] = [
            .init("operation", operation, privacy: .public),
            .init("attempt_id", UUID().uuidString, privacy: .public),
        ]
        logger.info("wishlist.mutation.started", fields: fields)
        guard let context = readContextAfterAccountSync() else {
            logger.warning(
                "wishlist.mutation.failed",
                fields: fields + [.init("reason", "unauthorized", privacy: .public)]
            )
            return .failure(.unauthorized)
        }
        let result = await request()
        guard readContextAfterAccountSync()?.session == context.session else {
            logger.info("wishlist.mutation.cancelled", fields: fields)
            return .failure(.unauthorized)
        }
        switch result {
        case .success:
            invalidateSnapshots(removedPrinting: printingKey)
            logger.info("wishlist.mutation.completed", fields: fields)
        case .failure(let error):
            logger.warning(
                "wishlist.mutation.failed",
                fields: fields + [.init("reason", Self.logReason(error), privacy: .public)]
            )
        }
        return result
    }

    package static func logReason(_ error: WishlistError) -> String {
        switch error {
        case .unauthorized: "unauthorized"
        case .notFound: "not_found"
        case .validation: "invalid_request"
        case .unavailable: "unavailable"
        }
    }

    private func invalidateSnapshots(removedPrinting: String?) {
        for index in snapshots.indices {
            snapshots[index].checkedAt = nil
            snapshots[index].version = UUID()
            if let removedPrinting {
                snapshots[index].entries.removeAll { $0.printingKey == removedPrinting }
            }
        }
        cache.write(snapshots)
        revision = UUID()
    }
}

extension EnvironmentValues {
    @Entry public var tcgWishlist: TCGWishlist? = nil
}
