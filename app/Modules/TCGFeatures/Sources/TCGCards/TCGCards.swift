//
//  TCGCards.swift
//  TCGFeatures
//
//  Created by Kamaal M Farah on 7/20/26.
//

import Foundation
import KamaalExtensions
import KamaalLogger
import Observation
import TCGCache
import TCGCardsCore
import TCGClient
import TCGDomain
import TCGListCore
import TCGListSupport
import TCGPreferences
import TCGUtils

@MainActor
@Observable
public final class TCGCards {
    private(set) var cards: [CardWithPrice] = []
    private(set) var availableIllustrators: Set<String> = []
    private(set) var availableRarities: Set<String> = []
    private(set) var availableSetNames: Set<String> = []
    private var pageRequest = ListRequest()
    var isLoadingNextPage: Bool { pageRequest.isLoading }
    private(set) var nextPageError: TCGCardsOperationError?
    private(set) var displayRefreshError: TCGCardsOperationError?

    let snapshot: CollectionSnapshotCache
    let now: () -> Date
    private let pricing: CollectionPricing
    private let listReads = InFlightRequests<ListCardsQuery, Result<CardCollectionPage, ListCardsErrors>>()
    private let detailReads = InFlightRequests<UUID, Result<CardWithPrice, OwnedCardReadError>>()
    public private(set) var collectionRevision = 0
    private(set) var deletedCardIDs: Set<UUID> = []
    private(set) var isLoadingPrices = false
    private var priceTasks: [UUID: Task<Void, Never>] = [:]
    private var loadingPriceTasks: Set<UUID> = []
    private var accountGeneration = UUID()
    private var accountSession = UUID()
    private var mutationRefresh: Task<Void, Never>?
    private var account: String?
    private var offlineSeed: [CardWithPrice] = []
    var onCollectionNotFound: (@MainActor (UUID) async -> Void)?

    var isShowingBinder = false
    var allocationAdjustments = 0
    var onCollectionMutation: (@MainActor () async -> Void)?
    private(set) var selectedCollection: CardBinderCollection?
    private let client: TCGClient
    private let logger: KamaalLogger
    private var downloadedCards: [CardWithPrice]?
    private var downloadedSelection: CardCollectionSummary?
    private let tags: CardTagStore
    private let mutations: CardMutationOperations
    var selectedCollectionSummary: CardCollectionSummary? { downloadedSelection ?? selectedCollection?.summary }
    var isReadOnly: Bool { downloadedCards != nil }
    private var collectionState = CardListStore(generation: 0)
    private var displayIdentity: TCGPreferences.DisplayIdentity?

    var isLoading: Bool { collectionState.status == .loading }
    var hasMoreCards: Bool { collectionState.nextCursor != nil }
    var nextScrollPage: TCGScrollPageID<Int>? {
        guard hasLoadedCurrentCollection, !isLoadingNextPage, nextPageError == nil,
            let cursor = collectionState.nextCursor
        else { return nil }
        return .init(scope: collectionState.generation, cursor: cursor)
    }

    var hasLoadedCurrentCollection: Bool { collectionState.status == .loaded }

    init(client: TCGClient, snapshot: CollectionSnapshotCache, now: @escaping () -> Date, logger: KamaalLogger) {
        self.client = client
        mutations = CardMutationOperations(client: client.cards)
        tags = CardTagStore(client: client.cards, now: now)
        self.logger = logger
        self.snapshot = snapshot
        self.now = now
        pricing = CollectionPricing(
            client: client.cards,
            snapshot: snapshot,
            now: now,
            backgroundTime: .system
        )
    }

    public func resumePriceRefreshAfterBackground() {
        pricing.resumeAfterBackground()
    }

    public static func `default`() -> TCGCards {
        TCGCards(
            client: .default(),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
    }

    public static func hasStartupCache(for account: String) -> Bool {
        CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot).containsSnapshot(for: account)
    }

    public static func startupCache(for account: String) async
        -> (cards: [CardWithPrice], collections: [CardBinderCollection])?
    {
        await CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot).startupRows(for: account)
    }

    public static func savedCollection(for account: String) async -> SavedCollection? {
        await CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot).savedCollection(for: account)
    }

    func useAccount(_ account: String?) {
        guard self.account != account else { return }

        self.account = account
        mutationRefresh?.cancel()
        accountGeneration = UUID()
        accountSession = UUID()
        pricing.clear()
        listReads.clear()
        detailReads.clear()
        tags.resetAccount()
        offlineSeed = []
        deletedCardIDs = []
        clearCollectionSelection()
        collectionState = CardListStore(generation: collectionState.generation)
        availableSetNames = []
        availableIllustrators = []
        availableRarities = []
        snapshot.useAccount(account)
    }

    func seedOnlineCollection(_ rows: [CardWithPrice]) {
        offlineSeed = rows
    }

    func cachedBinderRows(for scope: CollectionSnapshotCache.Scope, cardIDs: Set<UUID>) -> [CardWithPrice] {
        var previous = scope
        previous.revision = nil
        let cached = snapshot.rows(for: scope) ?? snapshot.rows(for: previous) ?? offlineSeed
        return cached.filter { cardIDs.contains($0.card.id) }.map(compatibleDisplay)
    }

    private var scope: CollectionSnapshotCache.Scope {
        let filters = collectionState.filters
        let query = filters.query?.trimmingByWhitespacesAndNewLines
        return .init(
            collectionID: selectedCollection?.id,
            game: filters.game,
            sets: filters.setNames.sorted(),
            illustrators: filters.illustrators.map { $0.lowercased() }.sorted(),
            rarities: filters.rarity?.queryParameters,
            tagID: filters.tagID,
            languages: filters.languages.isEmpty ? nil : filters.languages.sorted(),
            query: query,
            sort: filters.sort,
            revision: query?.isEmpty == false ? CollectionSnapshotCache.Scope.currentSearchRevision : nil
        )
    }

    func compatibleDisplay(_ entry: CardWithPrice) -> CardWithPrice {
        let cachedCurrency = entry.card.displayCurrency ?? entry.price?.price?.display?.preferredCurrency
        guard let displayIdentity, cachedCurrency != displayIdentity.currency else { return entry }

        return .init(
            card: entry.card.replacingDisplay(with: nil),
            price: nil,
            imageURL: entry.imageURL,
            contentHash: entry.contentHash,
            searchIdentifiers: entry.searchIdentifiers
        )
    }

    func validateCard(_ entry: CardWithPrice) async -> Result<CardWithPrice, OwnedCardReadError> {
        guard !isReadOnly else { return .success(entry) }

        let id = entry.card.id
        if deletedCardIDs.contains(id) { return .failure(.notFound) }
        if let verified = snapshot.verifiedCard(id, at: now()), verified.card.updatedAt >= entry.card.updatedAt {
            return .success(keepingPrice(for: compatibleDisplay(verified), cached: compatibleDisplay(entry)))
        }

        let owner = accountGeneration
        let collectionID = selectedCollection?.id
        let result = await detailReads.read(id) { [client] in await client.cards.details(id: id) }
        guard accountGeneration == owner, selectedCollection?.id == collectionID, !Task.isCancelled else {
            return .failure(.unavailable)
        }

        switch result {
        case .success(let details):
            snapshot.verify([details], at: now(), updating: nil)
            return .success(keepingPrice(for: details, cached: compatibleDisplay(entry)))
        case .failure(.notFound):
            deletedCardIDs.insert(entry.card.id)
            snapshot.removeCard(entry.card.id)
            offlineSeed.removeAll { $0.card.id == entry.card.id }
            setCards(cards.filter { $0.card.id != entry.card.id })
            return .failure(.notFound)
        case .failure(let error): return .failure(error)
        }
    }

    func needsPriceRefresh(for rows: [CardWithPrice], currency: Currency?, retry: Bool) -> Bool {
        !isReadOnly && pricing.needsRefresh(rows, currency: currency ?? displayIdentity?.currency, retry: retry)
    }

    func refreshedPrices(
        for rows: [CardWithPrice],
        currency: Currency?,
        retry: Bool
    ) async -> [CardWithPrice] {
        guard !isReadOnly else { return rows }

        let identity = displayIdentity
        let refreshed = await pricing.refresh(rows, currency: currency ?? identity?.currency, retry: retry)
        return currency != nil || identity == displayIdentity ? refreshed : rows
    }

    func keepingPrice(for details: CardWithPrice, cached: CardWithPrice?) -> CardWithPrice {
        guard details.price == nil, let cached, cached.card.updatedAt == details.card.updatedAt,
            cached.card.displayCurrency == details.card.displayCurrency
        else { return details }

        return .init(
            card: details.card.replacingDisplay(with: cached.card),
            price: cached.price,
            imageURL: details.imageURL ?? cached.imageURL,
            contentHash: details.contentHash,
            searchIdentifiers: details.searchIdentifiers
        )
    }

    private func restoredListRows(_ rows: [CardWithPrice]) -> [CardWithPrice] {
        let compatibleRows = rows.map(compatibleDisplay)
        guard !isReadOnly else { return compatibleRows }

        return pricing.restoringListPrices(
            compatibleRows,
            currency: displayIdentity?.currency,
            restoringSnapshot: collectionState.filters.sort?.field != .price
        )
    }

    private func clearVisiblePricing() {
        for task in priceTasks.values { task.cancel() }
        priceTasks.removeAll()
        loadingPriceTasks.removeAll()
        isLoadingPrices = false
    }

    private func refreshVisiblePrices(ids: Set<UUID>?, retry: Bool) {
        let generation = collectionState.generation
        let rows = ids.map { selected in cards.filter { selected.contains($0.card.id) } } ?? cards
        guard !rows.isEmpty else { return }

        let request = UUID()
        if needsPriceRefresh(for: rows, currency: nil, retry: retry) {
            loadingPriceTasks.insert(request)
            isLoadingPrices = true
        }
        priceTasks[request] = Task { [weak self] in
            guard let self else { return }

            defer {
                priceTasks.removeValue(forKey: request)
                loadingPriceTasks.remove(request)
                isLoadingPrices = !loadingPriceTasks.isEmpty
            }
            let identity = displayIdentity
            let refreshed = await refreshedPrices(for: rows, currency: nil, retry: retry)
            guard generation == collectionState.generation, identity == displayIdentity, !Task.isCancelled else {
                return
            }

            let byID = Dictionary(refreshed.map { ($0.card.id, $0) }, uniquingKeysWith: { first, _ in first })
            let previous = cards
            setCards(
                previous.map { row in
                    guard let updated = byID[row.card.id], updated.card.updatedAt == row.card.updatedAt else {
                        return row
                    }
                    return updated
                }
            )
            if previous != cards { snapshot.save(cards, for: scope) }
        }
    }

    func useDownloadedCards(_ cards: [CardWithPrice]) {
        downloadedCards = cards
        var tags: [UUID: CardTag] = [:]
        for entry in cards {
            for tag in entry.card.tags { tags[tag.id] = tag }
        }
        self.tags.useDownloadedTags(Array(tags.values))
        invalidateDisplayPrices()
        setCards(cards)
    }

    func selectDownloadedCollection(
        _ summary: CardCollectionSummary?,
        layout: CardBinderCollection?,
        loadsList: Bool
    ) async {
        downloadedSelection = summary
        selectedCollection = layout
        collectionState.status = .idle
        if loadsList { _ = await load(filters: .unfiltered) }
    }

    func restoreCollection(_ collection: CardBinderCollection?) {
        selectedCollection = collection
        invalidateDisplayPrices()
        let page = snapshot.page(for: scope)
        if let page { restoreSearchMatches(from: page) }
        setCards(restoredListRows(page?.cards ?? offlineSeed))
    }

    func selectCollection(_ collection: CardBinderCollection?, loadsList: Bool) async {
        let changed = selectedCollection?.id != collection?.id
        selectedCollection = collection
        if changed || (loadsList && !hasLoadedCurrentCollection && !isLoading) {
            invalidateDisplayPrices()
            if loadsList { _ = await load(filters: .unfiltered) }
        }
    }

    func clearCollectionSelection() {
        selectedCollection = nil
        isShowingBinder = false
        allocationAdjustments = 0
        invalidateDisplayPrices()
    }

    func cardPage(_ query: ListCardsQuery) async -> Result<CardCollectionPage, TCGCardsOperationError> {
        let identity = selectedCollection?.id
        let generation = collectionState.generation
        let result = await readListPage(query).mapError { _ in TCGCardsOperationError.serverUnavailable }
        guard selectedCollection?.id == identity else { return .failure(.serverUnavailable) }
        guard collectionState.generation == generation else { return .failure(.serverUnavailable) }
        return result
    }

    public func resetDisplayPrices() {
        displayIdentity = nil
        invalidateDisplayPrices()
        collectionState = CardListStore(generation: collectionState.generation)
        availableSetNames = []
        availableIllustrators = []
        availableRarities = []
    }

    public func refreshDisplayPrices(for identity: TCGPreferences.DisplayIdentity, refreshVisible: Bool) async {
        guard displayIdentity != identity else { return }
        let previous = displayIdentity
        displayIdentity = identity
        clearVisiblePricing()
        if previous != nil { setCards(restoredListRows(cards)) }
        if refreshVisible, !isShowingBinder { refreshVisiblePrices(ids: nil, retry: false) }
    }

    private func invalidateDisplayPrices() {
        clearVisiblePricing()
        collectionState.generation += 1
        collectionState.status = .idle
        collectionState.nextCursor = nil
        collectionState.visitedCursors = []
        collectionState.serverSearchMatchIDs = []
        cards = []
        pageRequest.cancel()
        nextPageError = nil
        displayRefreshError = nil
    }

    func matchesListFilters(_ filters: CardListFilters) -> Bool {
        selectedCollection?.id == collectionState.collectionID && filters == collectionState.filters
    }

    func load(filters: CardListFilters) async -> Result<Void, TCGCardsOperationError> {
        let pageCount = matchesListFilters(filters) ? max(1, collectionState.pageCount) : 1

        return await loadCollection(.init(filters: filters, pageCount: pageCount), force: false)
    }

    func loadNextPage() async -> Result<Void, TCGCardsOperationError> {
        guard collectionState.status == .loaded else { return .success(()) }
        guard !isLoadingNextPage else { return .success(()) }
        guard collectionState.nextCursor != nil else { return .success(()) }

        let generation = collectionState.generation
        let requestID = pageRequest.begin()
        nextPageError = nil

        let pages = CardCollectionPages(
            cards: cards,
            pagination: .init(
                nextCursor: collectionState.nextCursor,
                visitedCursors: collectionState.visitedCursors,
                pageCount: collectionState.pageCount
            )
        )
        let existingIDs = Set(cards.map(\.card.id))
        let result = await loadPage(after: pages, generation: generation)

        guard generation == collectionState.generation else { return .success(()) }

        guard pageRequest.finish(requestID) else { return .success(()) }

        switch result {
        case .failure(let error):
            nextPageError = error
            return .failure(error)
        case .success(nil): return .success(())
        case .success(let pages?):
            let newIDs = Set(pages.cards.map(\.card.id)).subtracting(existingIDs)
            publish(pages, checkedAt: nil, priceIDs: newIDs, retry: false)
            return .success(())
        }
    }

    private func loadCollection(
        _ request: CollectionRequest,
        force: Bool
    ) async -> Result<Void, TCGCardsOperationError> {
        let previousScope = scope
        let filters = request.filters
        clearVisiblePricing()
        if filters.game != collectionState.filters.game {
            availableSetNames = []
            availableIllustrators = []
            availableRarities = []
        }
        collectionState = CardListStore(
            collectionID: selectedCollection?.id,
            filters: filters,
            generation: collectionState.generation + 1,
            status: .loading,
            pageCount: request.pageCount
        )
        let generation = collectionState.generation
        let fields: [LogField] = [.init("attempt_id", UUID().uuidString, privacy: .public)]
        logger.info("collection.load.started", fields: fields)
        pageRequest.cancel()
        nextPageError = nil
        let cachedPage = snapshot.page(for: scope)
        if let cachedPage { restoreSearchMatches(from: cachedPage) }
        let canReuseRows =
            previousScope.collectionID == scope.collectionID && previousScope.sort == scope.sort
        let previousRows = canReuseRows && !cards.isEmpty ? cards : nil
        let usesDefaultOrder = filters.sort == nil
        let defaultRows = usesDefaultOrder ? snapshot.rows(for: .init(collectionID: selectedCollection?.id)) : nil
        let cached =
            cachedPage?.cards ?? defaultRows ?? previousRows ?? (usesDefaultOrder ? offlineSeed : [])
        setCards(restoredListRows(cached))

        if let downloadedCards {
            let scoped = downloadedCards.filter { entry in
                if let downloadedSelection {
                    let collectionID = downloadedSelection.isUnfiled ? nil : downloadedSelection.id
                    guard entry.card.collectionID == collectionID else { return false }
                }
                return filters.game == nil || entry.card.game == filters.game
            }
            availableSetNames = Set(scoped.map(\.card.setName))
            availableIllustrators = Set(scoped.filter { $0.card.game == .pokemon }.compactMap(\.card.illustrator))
            availableRarities = Set(scoped.compactMap { $0.card.rarity ?? $0.price?.price?.rarity })
            setCards(scoped)
            if let sort = filters.sort {
                let currency: Currency?
                if sort.field == .price {
                    // A single cached quote currency can be compared directly while offline.
                    let quoteCurrencies = Set(cards.compactMap { $0.price?.price?.marketEstimate?.currency })
                    let singleQuoteCurrency = quoteCurrencies.count == 1 ? quoteCurrencies.first : nil
                    let savedCurrency = cards.lazy.compactMap { $0.card.displayCurrency }.first
                    currency = singleQuoteCurrency ?? displayIdentity?.currency ?? savedCurrency ?? .usd
                } else {
                    currency = nil
                }
                cards = sort.ordered(
                    cards,
                    id: \.card.id,
                    name: \.card.name,
                    market: { row in currency.flatMap { CardListSort.marketAmount(row.price?.price, currency: $0) } },
                    collectorNumber: \.card.cardNumber,
                    updatedAt: \.card.updatedAt
                )
            }
            collectionState.status = .loaded
            logger.info(
                "collection.load.completed",
                fields: fields + [
                    .init("source", "offline", privacy: .public),
                    .init("result_count", object: cards.count, privacy: .public),
                ]
            )
            return .success(())
        }

        if let fresh = snapshot.freshPage(for: scope, at: now(), force: force), let list = fresh.list {
            restoreSearchMatches(from: fresh)
            setCards(restoredListRows(fresh.cards))
            availableSetNames = list.sets
            availableIllustrators = list.illustrators
            availableRarities = list.rarities ?? []
            collectionState.nextCursor = list.nextCursor
            collectionState.visitedCursors = list.visitedCursors
            collectionState.pageCount = list.pageCount
            collectionState.status = .loaded
            if list.requiresPricing != false { refreshVisiblePrices(ids: nil, retry: false) }
            logger.info(
                "collection.load.completed",
                fields: fields + [
                    .init("source", "cache", privacy: .public),
                    .init("result_count", object: cards.count, privacy: .public),
                ]
            )
            return .success(())
        }

        let result = await TCGCollectionListLoader.load(
            CardCollectionPages(cards: [], pagination: .init(nextCursor: nil, visitedCursors: [], pageCount: 0)),
            through: request.pageCount,
            pagination: \.pagination,
            fetch: { pages in await self.loadPage(after: pages, generation: generation) }
        )
        guard generation == collectionState.generation else {
            logger.info("collection.load.cancelled", fields: fields)
            return .success(())
        }
        if case .success(let pages?) = result, !Task.isCancelled {
            publish(pages, checkedAt: pages.pageCount == 1 ? now() : nil, priceIDs: nil, retry: force)
        }
        if collectionState.status == .loading { collectionState.status = .idle }
        if !Task.isCancelled {
            switch result {
            case .success where collectionState.status == .loaded:
                logger.info(
                    "collection.load.completed",
                    fields: fields + [
                        .init("source", "network", privacy: .public),
                        .init("result_count", object: cards.count, privacy: .public),
                    ]
                )
            case .failure where !cards.isEmpty:
                logger.warning(
                    "collection.load.retained",
                    fields: fields + [
                        .init("source", "cache", privacy: .public),
                        .init("result_count", object: cards.count, privacy: .public),
                    ]
                )
            case .failure:
                logger.warning("collection.load.failed", fields: fields)
            case .success:
                logger.info("collection.load.cancelled", fields: fields)
            }
        } else {
            logger.info("collection.load.cancelled", fields: fields)
        }
        return result.map { _ in () }
    }

    private func loadPage(after pages: CardCollectionPages, generation: Int) async -> Result<
        CardCollectionPages?, TCGCardsOperationError
    > {
        guard generation == collectionState.generation else { return .success(nil) }
        guard !Task.isCancelled else { return .success(nil) }

        let includesFilterOptions = pages.nextCursor == nil
        let result = await readListPage(
            .init(
                filters: collectionState.filters,
                cursor: pages.nextCursor,
                collectionID: selectedCollection?.id,
                includesFilterOptions: includesFilterOptions
            )
        )

        guard generation == collectionState.generation else { return .success(nil) }
        guard !Task.isCancelled else { return .success(nil) }

        switch result {
        case .failure(.collectionNotFound):
            if let id = selectedCollection?.id { await onCollectionNotFound?(id) }
            return .success(nil)
        case .failure:
            logger.error("Couldn't load the card collection.")
            return .failure(.serverUnavailable)
        case .success(let page):
            var updated = pages
            guard updated.append(page) else {
                logger.error("The collection page returned an invalid pagination cursor.")
                return .failure(.serverUnavailable)
            }

            if includesFilterOptions {
                availableSetNames = page.availableSetNames
                availableIllustrators = page.availableIllustrators
                availableRarities = page.availableRarities
            }

            snapshot.verify(page.cards, at: now(), updating: scope)
            return .success(updated)
        }
    }

    func listTags(query: String, cursor: String?, force: Bool) async -> Result<CardTagsPage, ListCardTagsError> {
        await tags.listTags(query: query, cursor: cursor, force: force)
    }

    func currentTag(_ tag: CardTag) -> CardTag { tags.currentTag(tag) }

    func updateTag(id: UUID, with values: NewCardTag) async -> Result<CardTag, UpdateCardTagError> {
        let session = accountSession
        let result = await tags.updateTag(id: id, with: values)
        guard session == accountSession else { return .failure(.unauthorized) }
        if case .success(let tag) = result {
            setCards(cards.map { $0.replacingTag(tag) })
            offlineSeed = offlineSeed.map { $0.replacingTag(tag) }
            snapshot.replaceTag(tag)
            scheduleMutationRefresh()
        }
        return result
    }

    private func readListPage(_ query: ListCardsQuery) async -> Result<CardCollectionPage, ListCardsErrors> {
        await listReads.read(query) { [client] in await client.cards.listPage(query) }
    }

    private func publish(
        _ pages: CardCollectionPages,
        checkedAt: Date?,
        priceIDs: Set<UUID>?,
        retry: Bool
    ) {
        let cached = Dictionary(cards.map { ($0.card.id, $0) }, uniquingKeysWith: { first, _ in first })
        recordServerSearchMatches(pages.cards)
        let rows = pricing.restoringListPrices(
            pages.cards,
            currency: displayIdentity?.currency,
            restoringSnapshot: false
        )
        setCards(
            rows.map { details in
                keepingPrice(for: details, cached: cached[details.card.id])
            }
        )
        let requiresPricing =
            pages.cards.contains { $0.price == nil }
            || priceIDs != nil && snapshot.freshPage(for: scope, at: now(), force: false)?.list?.requiresPricing == true
        snapshot.saveRead(
            cards,
            for: scope,
            checkedAt: checkedAt,
            list: .init(
                nextCursor: pages.nextCursor,
                visitedCursors: pages.visitedCursors,
                pageCount: pages.pageCount,
                sets: availableSetNames,
                illustrators: availableIllustrators,
                rarities: availableRarities,
                requiresPricing: requiresPricing
            )
        )
        if requiresPricing {
            refreshVisiblePrices(ids: priceIDs, retry: retry)
        }
        collectionState.nextCursor = pages.nextCursor
        collectionState.visitedCursors = pages.visitedCursors
        collectionState.pageCount = pages.pageCount
        collectionState.status = .loaded
    }

    func catalogSearch(game: ClientCardGame, name: String, cardNumber: String, cursor: String?) async -> Result<
        CardSearchResult, SearchPricingErrors
    > {
        await client.pricing.search(
            .init(game: game, query: "\(name) \(cardNumber)", languages: [], mode: .card, cursor: cursor, rarity: nil)
        )
    }

    func purchaseDefault(cardID: UUID) async -> PricedCard? {
        let result = await client.cards.prices(ids: [cardID])
        return try? result.get().first { $0.cardID == cardID }?.price.price
    }

    func addCard(_ payload: CreateCardPayload) async -> Result<Void, TCGCardsOperationError> {
        let identity = displayIdentity
        let account = self.account
        let result = await mutations.create(payload)
            .map { card in if self.account == account, displayIdentity == identity { insertCard(card) } }
        logMutation(.create, result: result)
        if case .success = result, self.account == account {
            invalidateCollectionReads()
            await refreshAfterMutation()
        }
        return result
    }

    func updateCard(id: UUID, values: CardFormValues, includesTags: Bool) async -> Result<
        CardWithPrice, TCGCardsOperationError
    > {
        await updateCard(
            id: id,
            payload: values.payload(includesTags: includesTags),
            operation: .update,
            refreshInBackground: false
        )
    }

    func saveCardEdits(id: UUID, values: CardFormValues, includesTags: Bool) async -> Result<
        CardWithPrice, TCGCardsOperationError
    > {
        await updateCard(
            id: id,
            payload: values.payload(includesTags: includesTags),
            operation: .update,
            refreshInBackground: true
        )
    }

    func saveCardTags(id: UUID, selections: [CardTagSelection]) async -> Result<CardWithPrice, TCGCardsOperationError> {
        let account = self.account
        let result = await mutations.replaceTags(id: id, selections: selections)
        logMutation(.tags, result: result)
        if case .success(let details) = result, self.account == account {
            setCards(
                cards.map { row in
                    guard row.card.id == id else { return row }
                    let hasMatchingPrice =
                        row.card.purchases == details.card.purchases
                        && row.card.displayCurrency == details.card.displayCurrency
                    return CardWithPrice(
                        card: details.card,
                        price: hasMatchingPrice ? row.price : nil,
                        imageURL: details.imageURL ?? row.imageURL,
                        contentHash: details.contentHash,
                        searchIdentifiers: details.searchIdentifiers
                    )
                }
            )
            scheduleMutationRefresh()
        }
        return result
    }

    func moveCard(_ card: Card, to collectionID: UUID) async -> Result<CardWithPrice, TCGCardsOperationError> {
        let payload = UpdateCardPayload(
            notes: card.notes,
            purchases: card.purchases,
            collectionID: collectionID,
            tags: nil
        )
        return await updateCard(id: card.id, payload: payload, operation: .move, refreshInBackground: false)
    }

    private func updateCard(
        id: UUID,
        payload: UpdateCardPayload,
        operation: Mutation,
        refreshInBackground: Bool
    ) async -> Result<CardWithPrice, TCGCardsOperationError> {
        let identity = displayIdentity
        let account = self.account
        let result = await mutations.update(id: id, payload: payload)
            .map { card in
                if self.account == account, displayIdentity == identity {
                    replaceCard(card, id: id)
                    allocationAdjustments = card.card.allocationAdjustments ?? 0
                }
                return card
            }
        logMutation(operation, result: result)
        if case .success = result, self.account == account {
            if refreshInBackground {
                scheduleMutationRefresh()
            } else {
                invalidateCollectionReads()
                await refreshAfterMutation()
            }
        }
        return result
    }

    private func scheduleMutationRefresh() {
        let loadedScope = hasLoadedCurrentCollection ? scope : nil
        invalidateCollectionReads()
        if let loadedScope { snapshot.save(cards, for: loadedScope) }
        mutationRefresh = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await refreshAfterMutation()
        }
    }

    private func refreshAfterMutation() async {
        await refresh(force: true)
        guard !Task.isCancelled else { return }
        await onCollectionMutation?()
    }

    func deleteCard(id: UUID) async -> Result<Void, TCGCardsOperationError> {
        await performDeletion(ids: [id])
            .flatMap { result in
                result.deletedIDs.contains(id) ? .success(()) : .failure(.notFound)
            }
    }

    func deleteCards(ids: [UUID]) async -> [TCGCardsOperationError] {
        switch await performDeletion(ids: ids) {
        case .success(let result): result.notFoundIDs.map { _ in .notFound }
        case .failure(let error): [error]
        }
    }

    private func performDeletion(ids: [UUID]) async -> Result<DeleteCardsResult, TCGCardsOperationError> {
        guard !ids.isEmpty else { return .success(DeleteCardsResult(deletedIDs: [], notFoundIDs: [])) }
        switch await client.cards.delete(ids: ids) {
        case .success(let result):
            let deletedIDs = Set(result.deletedIDs)
            let missingCount = result.notFoundIDs.count
            let fields: [LogField] = [
                .init("operation", "delete", privacy: .public),
                .init("deleted_count", object: deletedIDs.count, privacy: .public),
                .init("missing_count", object: missingCount, privacy: .public),
            ]
            if deletedIDs.isEmpty {
                logger.warning(
                    "cards.mutation.failed",
                    fields: fields + [.init("reason", "not_found", privacy: .public)]
                )
            } else if missingCount > 0 {
                logger.warning("cards.mutation.partial", fields: fields)
            } else {
                logger.info("cards.mutation.completed", fields: fields)
            }
            if !deletedIDs.isEmpty {
                invalidateCollectionReads()
                deletedCardIDs.formUnion(deletedIDs)
                for id in deletedIDs { snapshot.removeCard(id) }
                offlineSeed.removeAll { deletedIDs.contains($0.card.id) }
                setCards(cards.filter { !deletedIDs.contains($0.card.id) })
                if collectionState.status == .loaded { collectionState.status = .idle }
                await refresh(force: true)
                await onCollectionMutation?()
            }
            return .success(result)
        case .failure:
            logger.warning(
                "cards.mutation.failed",
                fields: [
                    .init("operation", "delete", privacy: .public),
                    .init("reason", "unavailable", privacy: .public),
                ]
            )
            return .failure(.serverUnavailable)
        }
    }

    private enum Mutation: String {
        case create, update, move, tags
    }

    private func logMutation<Value>(_ operation: Mutation, result: Result<Value, TCGCardsOperationError>) {
        switch result {
        case .success:
            logger.info(
                "cards.mutation.completed",
                fields: [
                    .init("operation", operation.rawValue, privacy: .public)
                ]
            )
        case .failure(let error):
            let reason: String =
                switch error {
                case .validation: "validation"
                case .notFound: "not_found"
                case .serverUnavailable: "unavailable"
                }
            logger.warning(
                "cards.mutation.failed",
                fields: [
                    .init("operation", operation.rawValue, privacy: .public),
                    .init("reason", reason, privacy: .public),
                ]
            )
        }
    }

    public func exportCards() async -> Result<URL, CardsExportError> {
        switch await client.cards.exportCards() {
        case .success(let collection): return CardsCSV.export(collection).mapError { _ in .fileWriteFailed }
        case .failure(let error): return .failure(.collection(error))
        }
    }

    public func downloadCardsTemplate() -> Result<URL, CardsExportError> {
        CardsCSV.export([]).mapError { _ in .fileWriteFailed }
    }

    func importCards(_ payload: ImportCardsPayload) async -> Result<CardsImportCompletion, CardBackupErrors> {
        let fields: [LogField] = [.init("attempt_id", UUID().uuidString, privacy: .public)]
        logger.info(
            "cards.import.started",
            fields: fields + [.init("submitted_count", object: payload.cards.count, privacy: .public)]
        )
        switch await client.cards.importCards(payload) {
        case .failure(let error):
            let reason =
                switch error {
                case .requestFailed: "request_failed"
                case .invalidResponse: "response_processing_failed"
                case .unauthorized: "unauthorized"
                case .badRequest: "invalid_request"
                case .unknown: "unknown"
                }
            logger.warning("cards.import.failed", fields: fields + [.init("reason", reason, privacy: .public)])
            return .failure(error)
        case .success(let result):
            logger.info(
                "cards.import.accepted",
                fields: fields + [.init("imported_count", object: result.importedCount, privacy: .public)]
            )
            allocationAdjustments = result.allocationAdjustments ?? 0
            invalidateCollectionReads()
            await onCollectionMutation?()
            let expectedGeneration = collectionState.generation + 1
            let refresh = await refreshCollection(force: true)
            if Task.isCancelled || collectionState.generation != expectedGeneration {
                logger.info("cards.import.refresh_cancelled", fields: fields)
            } else {
                switch refresh {
                case .success: logger.info("cards.import.refreshed", fields: fields)
                case .failure: logger.warning("cards.import.refresh_failed", fields: fields)
                }
            }
            return .success(.init(result: result, needsRefresh: (try? refresh.get()) == nil))
        }
    }

    func retryImportRefresh() async -> Bool {
        let result = await refreshCollection(force: true)
        return (try? result.get()) != nil
    }

    func invalidateCollectionReads() {
        mutationRefresh?.cancel()
        collectionRevision += 1
        snapshot.invalidateReads()
        accountGeneration = UUID()
        collectionState.generation += 1
        collectionState.status = .idle
        clearVisiblePricing()
        listReads.clear()
        detailReads.clear()
        pageRequest.cancel()
        tags.invalidateReads()
    }

    func refresh(force: Bool) async {
        guard !isShowingBinder else { return }

        let identity = displayIdentity
        displayRefreshError = nil
        let result = await refreshCollection(force: force)
        guard identity == displayIdentity, !Task.isCancelled else { return }
        if case .failure(let error) = result { displayRefreshError = error }
    }

    private func refreshCollection(force: Bool) async -> Result<Void, TCGCardsOperationError> {
        await loadCollection(
            .init(filters: collectionState.filters, pageCount: max(1, collectionState.pageCount)),
            force: force
        )
    }

    private func setCards(_ cards: [CardWithPrice]) {
        self.cards = collectionState.visibleRows(
            cards,
            deletedCardIDs: deletedCardIDs,
            selectedCollection: selectedCollection
        )
    }

    private func restoreSearchMatches(from page: CollectionSnapshotCache.Page) {
        guard page.list != nil else { return }
        recordServerSearchMatches(page.cards)
    }

    private func recordServerSearchMatches(_ rows: [CardWithPrice]) {
        guard !isReadOnly, scope.query?.isEmpty == false else { return }
        collectionState.serverSearchMatchIDs = Set(rows.map(\.card.id))
    }

    private func insertCard(_ card: CardWithPrice) {
        setCards(cards.prepended(card))
    }

    private func replaceCard(_ card: CardWithPrice, id: UUID) {
        collectionState.serverSearchMatchIDs.remove(id)
        setCards(cards.map { $0.card.id == id ? card : $0 })
    }

    private struct CollectionRequest {
        let filters: CardListFilters
        let pageCount: Int
    }
}
