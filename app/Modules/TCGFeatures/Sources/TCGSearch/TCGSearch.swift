//
//  TCGSearch.swift
//  TCGFeatures
//

import Foundation
import KamaalExtensions
import KamaalLogger
import Observation
import TCGClient
import TCGCurrency
import TCGDesignSystem
import TCGUtils

@MainActor
@Observable
public final class TCGSearch {
    private(set) var results: [PricedCard] = []
    private var rarityChoices: [RarityScope: Set<String>] = [:]

    struct RarityScope: Hashable {
        let game: ClientCardGame
        let languages: [ClientCardLanguage]
    }

    func availableRarities(game: ClientCardGame, languages: Set<ClientCardLanguage>) -> Set<String> {
        rarityChoices[.init(game: game, languages: ClientCardLanguage.normalized(languages, for: game))] ?? []
    }

    private(set) var isSearching = false
    private(set) var hasSearched = false
    private(set) var nextCursor: String?
    private(set) var didFailToLoadNextPage = false

    var isLoadingNextPage: Bool { activePageID != nil }
    var nextScrollPage: TCGScrollPageID<UUID>? {
        guard !isSearching, !isLoadingNextPage, !didFailToLoadNextPage, let completedSearchID, let nextCursor else {
            return nil
        }
        return .init(scope: completedSearchID, cursor: nextCursor)
    }
    private(set) var completedSearch: SearchIdentity?
    private(set) var displayRefreshError: TCGSearchOperationError?
    let history: TCGSearchHistoryStore

    struct SearchIdentity: Equatable {
        let request: PricingSearchQuery

        var query: String { request.query }
        var mode: ClientCardSearchMode { request.mode }

        init(_ request: PricingSearchQuery) {
            self.request = request.forPage(cursor: nil)
        }
    }

    private let client: TCGClient
    private let logger: KamaalLogger
    private var activeSearchID: UUID?
    private var completedSearchID: UUID?
    private var activePageID: UUID?
    private var displayIdentity: TCGCurrency.DisplayIdentity?
    private var collectionRevision: Int?
    private var lastSearch: SearchIdentity?
    private var pageCount = 0

    convenience init(client: TCGClient, history: TCGSearchHistoryStore) {
        self.init(client: client, history: history, logger: TCGLogging.logger(from: TCGSearch.self))
    }

    init(client: TCGClient, history: TCGSearchHistoryStore, logger: KamaalLogger) {
        self.client = client
        self.logger = logger
        self.history = history
    }

    /// Creates search state with the production client and device-local history.
    ///
    /// - Returns: A feature whose history persists across app launches.
    public static func `default`() -> TCGSearch {
        TCGSearch(client: .default(), history: TCGSearchHistoryStore(defaults: .standard, now: Date.init))
    }

    public func resetDisplayPrices() {
        displayIdentity = nil
        lastSearch = nil
        clear()
    }

    public func refreshDisplayPrices(for identity: TCGCurrency.DisplayIdentity) async {
        guard displayIdentity != identity else { return }
        guard displayIdentity != nil else {
            displayIdentity = identity
            return
        }
        displayIdentity = identity
        clear()
        await refresh()
    }

    public func refreshCollectionOwnership(for revision: Int) async {
        let previousRevision = collectionRevision
        guard previousRevision.map({ revision > $0 }) ?? true else { return }
        collectionRevision = revision
        guard completedSearch != nil, completedSearch == lastSearch, !isSearching else { return }
        await refresh()
    }

    func refresh() async {
        guard let request = lastSearch else { return }
        let identity = displayIdentity
        displayRefreshError = nil
        let result = await searchWithOutcome(request.request)
        guard displayIdentity == identity, !Task.isCancelled else { return }
        if case .failure(let error) = result { displayRefreshError = error }
    }

    func search(_ request: PricingSearchQuery) async -> Result<Void, TCGSearchOperationError> {
        await searchWithOutcome(request).map { _ in () }
    }

    func searchWithOutcome(_ request: PricingSearchQuery) async -> Result<Bool, TCGSearchOperationError> {
        let game = request.game
        let query = request.query
        let searchID = UUID()
        let context: [LogField] = [
            .init("attempt_id", searchID.uuidString, privacy: .public),
            .init("game", game.rawValue, privacy: .public),
            .init("page", request.cursor == nil ? "first" : "next", privacy: .public),
        ]
        logger.info("pricing.search.started", fields: context)
        lastSearch = SearchIdentity(request)
        let depth = request.cursor == nil && completedSearch == lastSearch ? max(1, pageCount) : 1
        activePageID = nil
        if completedSearch != lastSearch {
            nextCursor = nil
            didFailToLoadNextPage = false
        }
        activeSearchID = searchID
        isSearching = true
        defer {
            if activeSearchID == searchID {
                activeSearchID = nil
                isSearching = false
            }
        }

        let initial = TCGCollectionListSession<PricedCard, String>(
            rows: [],
            pagination: .init(
                nextCursor: request.cursor,
                visitedCursors: [],
                pageCount: request.cursor == nil ? depth : 0
            ),
            identity: \.id
        )
        let isCurrent: @MainActor @Sendable () -> Bool = { self.activeSearchID == searchID }
        let result = await readWithCurrentOwnership(isCurrent: isCurrent) {
            await initial.read(
                request.cursor == nil ? .refresh : .nextPage,
                rows: \.matches,
                nextCursor: \.nextCursor,
                invalidCursor: SearchPricingErrors.unavailable,
                isCurrent: isCurrent,
                fetch: { await self.client.pricing.search(request.forPage(cursor: $0)) }
            )
        }
        guard !Task.isCancelled, activeSearchID == searchID else {
            logger.info(
                "Cancelled a superseded card pricing search",
                fields: context + [.init("queryLength", object: query.count, privacy: .public)]
            )
            return .success(false)
        }

        return
            result
            .map { loaded in
                guard let loaded else { return false }
                if let choices = loaded.firstPage.availableRarities {
                    let languages = ClientCardLanguage.normalized(request.languages, for: request.game)
                    rarityChoices[.init(game: request.game, languages: languages)] = choices
                }
                results = loaded.pages.rows
                nextCursor = loaded.pages.pagination.nextCursor
                pageCount = loaded.pages.pagination.pageCount
                didFailToLoadNextPage = false
                hasSearched = true
                completedSearch = SearchIdentity(request)
                completedSearchID = searchID
                if request.cursor == nil {
                    logger.info(
                        "pricing.search.completed",
                        fields: context + [.init("result_count", object: results.count, privacy: .public)]
                    )
                }
                return true
            }
            .mapError { error -> TCGSearchOperationError in
                let fields = context + [.init("queryLength", object: query.count, privacy: .public)]
                switch error {
                case .badRequest(let validations):
                    logger.warning(
                        "Card pricing search failed",
                        fields: [
                            .init("reason", "invalid_query", privacy: .public),
                            .init("validationCount", object: validations.count, privacy: .public),
                        ] + fields
                    )
                    return .invalidQuery
                case .unauthorized:
                    logger.warning(
                        "Card pricing search failed",
                        fields: [
                            .init("reason", "unauthorized", privacy: .public)
                        ] + fields
                    )
                    return .serverUnavailable
                case .unavailable:
                    logger.warning(
                        "Card pricing search failed",
                        fields: [
                            .init("reason", "server_unavailable", privacy: .public)
                        ] + fields
                    )
                    return .serverUnavailable
                case .unknown(let status, _, let cause):
                    let details: [LogField] =
                        cause.map {
                            [.init("description", $0.localizedDescription), .init("error", String(describing: $0))]
                        } ?? []
                    logger.error(
                        "Card pricing search failed",
                        fields: [
                            .init("reason", "unknown", privacy: .public),
                            .init("status", "\(status)", privacy: .public),
                        ] + fields + details
                    )
                    return .serverUnavailable
                }
            }
    }

    func loadNextPage(_ cursor: String, retry: Bool) async {
        guard !Task.isCancelled, !isSearching, !isLoadingNextPage, cursor == nextCursor,
            !didFailToLoadNextPage || retry, let request = completedSearch?.request
        else { return }

        let pageID = UUID()
        let fields: [LogField] = [
            .init("attempt_id", pageID.uuidString, privacy: .public),
            .init("game", request.game.rawValue, privacy: .public),
            .init("page", "next", privacy: .public),
        ]
        logger.info("pricing.search.started", fields: fields)
        activePageID = pageID
        didFailToLoadNextPage = false
        defer {
            if activePageID == pageID { activePageID = nil }
        }

        let result = await client.pricing.search(request.forPage(cursor: cursor))
        guard !Task.isCancelled, activePageID == pageID else {
            logger.info("Cancelled a superseded card pricing search", fields: fields)
            return
        }

        switch result {
        case .success(let page):
            var seenIDs = Set(results.map(\.id))
            let appended = page.matches.filter { seenIDs.insert($0.id).inserted }
            results.append(contentsOf: appended)
            nextCursor = page.nextCursor
            pageCount += 1
            logger.info(
                "pricing.search.completed",
                fields: fields + [.init("result_count", object: appended.count, privacy: .public)]
            )
        case .failure:
            didFailToLoadNextPage = true
            logger.warning("Card pricing search failed", fields: fields)
        }
    }

    private func readWithCurrentOwnership<Output>(
        isCurrent: @MainActor @Sendable () -> Bool,
        read: () async -> Output
    ) async -> Output {
        while true {
            let revision = collectionRevision
            let result = await read()
            if revision == collectionRevision || Task.isCancelled || !isCurrent() { return result }
        }
    }

    public func setWishlistMembership(_ saved: Bool, for printingKey: String) {
        for index in results.indices where results[index].printingKey == printingKey {
            results[index].isWishlisted = saved
        }
    }

    func cancel() {
        activePageID = nil
        activeSearchID = nil
        isSearching = false
    }

    func clear() {
        cancel()
        displayRefreshError = nil
        results = []
        pageCount = 0
        hasSearched = false
        nextCursor = nil
        didFailToLoadNextPage = false
        completedSearch = nil
        completedSearchID = nil
    }
}
