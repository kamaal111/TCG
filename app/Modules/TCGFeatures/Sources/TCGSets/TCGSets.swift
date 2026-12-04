import Foundation
import KamaalLogger
import Observation
import SwiftUI
import TCGCache
import TCGCardDetails
import TCGClient
import TCGUtils

@MainActor
@Observable
public final class TCGSets {
    enum Scope: Codable, Hashable, Sendable {
        case list(game: ClientCardGame, query: String, inProgress: Bool, groupingVersion: Int?)
        // Old snapshots store the raw sort value. Keep it as part of the decoded cache key.
        case orderedList(
            game: ClientCardGame,
            query: String,
            section: CatalogSetListSection,
            sort: String?,
            options: ListOptions?
        )
        case checklist(
            game: ClientCardGame,
            setID: String,
            query: String?,
            filter: CatalogChecklistFilter,
            sort: CardListSort,
            rarities: [String]?,
            illustrators: [String]?
        )

        static func list(
            game: ClientCardGame,
            query: String,
            section: CatalogSetListSection,
            options: ListOptions
        ) -> Self {
            if options.isEmpty, section != .allSets {
                return .list(game: game, query: query, inProgress: section == .inProgress, groupingVersion: 1)
            }
            return .orderedList(game: game, query: query, section: section, sort: nil, options: options)
        }

        static func checklist(
            for destination: CatalogSetDestination,
            query: String?,
            filter: CatalogChecklistFilter,
            sort: CardListSort,
            rarity: CardFilterSelection,
            illustrators: CardFilterSelection
        ) -> Self {
            .checklist(
                game: destination.game,
                setID: destination.set.id,
                query: query,
                filter: filter,
                sort: sort,
                rarities: rarity.queryParameters,
                illustrators: illustrators.queryParameters
            )
        }
    }

    private enum Page: Codable, Sendable {
        case list(CatalogSetPage<CatalogSetSummary>)
        case checklist(CatalogChecklistPage)

        var list: CatalogSetPage<CatalogSetSummary>? {
            guard case .list(let page) = self else { return nil }
            return page
        }

        var checklist: CatalogChecklistPage? {
            guard case .checklist(let page) = self else { return nil }
            return page
        }
    }

    private static let checklistOrderKey = "TCGSets.checklistOrder"
    private let client: TCGSetsClient
    private let cache: CursorPageCache<Scope, Page, CatalogSetsError>
    let logger: KamaalLogger
    @ObservationIgnored private var collectionRevision = 0
    @ObservationIgnored private let preferences: UserDefaults?

    var checklistOrder: CatalogChecklistOrder {
        didSet { preferences?.set(checklistOrder.rawValue, forKey: Self.checklistOrderKey) }
    }

    public convenience init(client: TCGSetsClient) {
        self.init(client: client, accountID: nil)
    }

    public convenience init(client: TCGSetsClient, accountID: (() -> String?)?) {
        self.init(client: client, accountID: accountID, preferences: nil)
    }

    public convenience init(client: TCGSetsClient, accountID: (() -> String?)?, preferences: UserDefaults?) {
        self.init(
            client: client,
            accountID: accountID,
            cacheRoot: .cachesDirectory.appending(path: "Sets-v3", directoryHint: .isDirectory),
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: preferences
        )
    }

    convenience init(client: TCGSetsClient, accountID: (() -> String?)?, cacheRoot: URL, now: @escaping () -> Date) {
        self.init(
            client: client,
            accountID: accountID,
            cacheRoot: cacheRoot,
            now: now,
            logger: TCGLogging.logger(from: TCGSets.self)
        )
    }

    convenience init(
        client: TCGSetsClient,
        accountID: (() -> String?)?,
        cacheRoot: URL,
        now: @escaping () -> Date,
        logger: KamaalLogger
    ) {
        self.init(
            client: client,
            accountID: accountID,
            cacheRoot: cacheRoot,
            now: now,
            logger: logger,
            preferences: nil
        )
    }

    private init(
        client: TCGSetsClient,
        accountID: (() -> String?)?,
        cacheRoot: URL,
        now: @escaping () -> Date,
        logger: KamaalLogger,
        preferences: UserDefaults?
    ) {
        self.client = client
        self.logger = logger
        self.preferences = preferences
        checklistOrder =
            preferences?.string(forKey: Self.checklistOrderKey).flatMap(CatalogChecklistOrder.init(rawValue:))
            ?? .ascending
        cache = CursorPageCache(
            storage: .init(accountID: accountID, root: cacheRoot, namespace: TCGClient.authenticationStorageNamespace),
            policy: .init(
                lifetime: 24 * 60 * 60,
                capacity: 128,
                failures: (.unauthorized, .unavailable)
            ),
            now: now
        )
    }

    public func updateAccount() { cache.updateAccount() }

    public func updateCollectionRevision(_ revision: Int) {
        guard revision > collectionRevision else {
            cache.updateAccount()
            return
        }
        collectionRevision = revision
        cache.invalidate()
    }

    func freshFirstPageID(for scope: Scope) -> UUID? {
        cache.freshFirstPageID(for: scope)
    }

    func list(
        game: ClientCardGame,
        query: String,
        section: CatalogSetListSection,
        options: ListOptions,
        cursor: String?,
        force: Bool
    ) async -> Result<CachedCursorPage<CatalogSetPage<CatalogSetSummary>>, CatalogSetsError> {
        let scope = Scope.list(game: game, query: query, section: section, options: options)
        let result = await cache.load(scope: scope, cursor: cursor, force: force) {
            let response = await self.client.list(
                game: game,
                query: query,
                section: section,
                options: options,
                cursor: cursor
            )
            return response.map(Page.list)
        }
        return typedPage(result, read: \.list)
    }

    func checklist(
        for destination: CatalogSetDestination,
        query: String?,
        filter: CatalogChecklistFilter,
        sort: CardListSort,
        rarity: CardFilterSelection,
        illustrators: CardFilterSelection,
        cursor: String?,
        force: Bool
    ) async -> Result<CachedCursorPage<CatalogChecklistPage>, CatalogSetsError> {
        let scope = Scope.checklist(
            for: destination,
            query: query,
            filter: filter,
            sort: sort,
            rarity: rarity,
            illustrators: illustrators
        )
        let result = await cache.load(scope: scope, cursor: cursor, force: force) {
            let response = await self.client.checklist(
                game: destination.game,
                setID: destination.set.id,
                query: query,
                filter: filter,
                sort: sort,
                rarity: rarity,
                illustrators: illustrators,
                cursor: cursor
            )
            return response.map(Page.checklist)
        }
        return typedPage(result, read: \.checklist)
    }

    private func typedPage<Value: Sendable>(
        _ result: Result<CachedCursorPage<Page>, CatalogSetsError>,
        read: KeyPath<Page, Value?>
    ) -> Result<CachedCursorPage<Value>, CatalogSetsError> {
        result.flatMap { page in
            guard let value = page.value[keyPath: read] else { return .failure(.unavailable) }
            return .success(page.map { _ in value })
        }
    }

    func detail(for card: CatalogSetCard, in destination: CatalogSetDestination) async -> CardVariantGroup? {
        let result = await client.detail(
            game: destination.game,
            setID: destination.set.id,
            number: card.number,
            printingKey: card.printing?.key
        )
        guard case .success(let printings) = result, let first = printings.first else { return nil }
        if card.printing != nil, printings.count != 1 { return nil }
        return CardVariantGroup(card: first, variants: printings)
    }
}

extension View {
    public func tcgSets(_ sets: TCGSets) -> some View { environment(sets) }
}
