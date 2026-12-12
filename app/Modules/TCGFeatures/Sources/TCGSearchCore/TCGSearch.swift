//
//  TCGSearch.swift
//  TCGFeatures
//

import Foundation
import KamaalExtensions
import KamaalLogger
import Observation
import TCGClient
import TCGListCore
import TCGPreferences
import TCGUtils

@MainActor
@Observable
public final class TCGSearch {
    package private(set) var results: [PricedCard] = []
    private var rarityChoices: [RarityScope: Set<String>] = [:]

    struct RarityScope: Hashable {
        let game: ClientCardGame?
        let languages: [ClientCardLanguage]
    }

    package func availableRarities(game: ClientCardGame?, languages: Set<ClientCardLanguage>) -> Set<String> {
        rarityChoices[.init(game: game, languages: ClientCardLanguage.normalized(languages, for: game))] ?? []
    }

    package var isSearching: Bool { searchRequest.isLoading }
    package private(set) var hasSearched = false
    package private(set) var nextCursor: String?
    package private(set) var didFailToLoadNextPage = false

    package var isLoadingNextPage: Bool { pageRequest.isLoading }
    package var nextScrollPage: TCGScrollPageID<UUID>? {
        guard !isSearching, !isLoadingNextPage, !didFailToLoadNextPage, let completedSearchID, let nextCursor else {
            return nil
        }
        return .init(scope: completedSearchID, cursor: nextCursor)
    }
    package private(set) var completedSearch: SearchIdentity?
    package private(set) var displayRefreshError: TCGSearchOperationError?
    package let history: TCGSearchHistoryStore

    package struct SearchIdentity: Equatable {
        package let request: PricingSearchQuery

        package var query: String { request.query }
        package var mode: ClientCardSearchMode { request.mode }

        package init(_ request: PricingSearchQuery) {
            self.request = request.forPage(cursor: nil)
        }
    }

    private let client: TCGClient
    private let logger: KamaalLogger
    private var searchRequest = ListRequest()
    private var completedSearchID: UUID?
    private var pageRequest = ListRequest()
    private var displayIdentity: TCGPreferences.DisplayIdentity?
    private var collectionRevision: Int?
    private var lastSearch: SearchIdentity?
    private var visitedCursors: Set<String> = []
    private var pageCount = 0

    package init(client: TCGClient, history: TCGSearchHistoryStore, logger: KamaalLogger) {
        self.client = client
        self.logger = logger
        self.history = history
    }

    /// Creates search state with the production client and device-local history.
    ///
    /// - Returns: A feature whose history persists across app launches.
    public static func `default`() -> TCGSearch {
        TCGSearch(
            client: .default(),
            history: TCGSearchHistoryStore(defaults: .standard, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
    }

    public func resetDisplayPrices() {
        displayIdentity = nil
        lastSearch = nil
        clear()
    }

    public func refreshDisplayPrices(for identity: TCGPreferences.DisplayIdentity) async {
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

    package func refresh() async {
        guard let request = lastSearch else { return }
        let identity = displayIdentity
        displayRefreshError = nil
        let result = await searchWithOutcome(request.request)
        guard displayIdentity == identity, !Task.isCancelled else { return }
        if case .failure(let error) = result { displayRefreshError = error }
    }

    package func search(_ request: PricingSearchQuery) async -> Result<Void, TCGSearchOperationError> {
        await searchWithOutcome(request).map { _ in () }
    }

    package func searchWithOutcome(_ request: PricingSearchQuery) async -> Result<Bool, TCGSearchOperationError> {
        let game = request.game
        let query = request.query
        let searchID = searchRequest.begin()
        let context: [LogField] = [
            .init("attempt_id", searchID.uuidString, privacy: .public),
            .init("game", game?.rawValue ?? "all", privacy: .public),
            .init("page", request.cursor == nil ? "first" : "next", privacy: .public),
        ]
        logger.info("pricing.search.started", fields: context)
        lastSearch = SearchIdentity(request)
        let depth = request.cursor == nil && completedSearch == lastSearch ? max(1, pageCount) : 1
        pageRequest.cancel()
        if completedSearch != lastSearch {
            nextCursor = nil
            didFailToLoadNextPage = false
        }
        defer {
            searchRequest.finish(searchID)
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
        let isCurrent: @MainActor @Sendable () -> Bool = { self.searchRequest.isCurrent(searchID) }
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
        guard !Task.isCancelled, searchRequest.isCurrent(searchID) else {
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
                visitedCursors = loaded.pages.pagination.visitedCursors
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

    package func loadNextPage(_ cursor: String, retry: Bool) async {
        guard !Task.isCancelled, !isSearching, !isLoadingNextPage, cursor == nextCursor,
            !didFailToLoadNextPage || retry, let request = completedSearch?.request
        else { return }

        let pageID = pageRequest.begin()
        let fields: [LogField] = [
            .init("attempt_id", pageID.uuidString, privacy: .public),
            .init("game", request.game?.rawValue ?? "all", privacy: .public),
            .init("page", "next", privacy: .public),
        ]
        logger.info("pricing.search.started", fields: fields)
        didFailToLoadNextPage = false
        defer {
            pageRequest.finish(pageID)
        }

        let result = await client.pricing.search(request.forPage(cursor: cursor))
        guard !Task.isCancelled, pageRequest.isCurrent(pageID) else {
            logger.info("Cancelled a superseded card pricing search", fields: fields)
            return
        }

        switch result {
        case .success(let page):
            var session = TCGCollectionListSession(
                rows: results,
                pagination: .init(nextCursor: cursor, visitedCursors: visitedCursors, pageCount: pageCount),
                identity: \.id
            )
            guard session.append(page.matches, nextCursor: page.nextCursor) else {
                didFailToLoadNextPage = true
                return
            }
            let appendedCount = session.rows.count - results.count
            results = session.rows
            visitedCursors = session.pagination.visitedCursors
            nextCursor = session.pagination.nextCursor
            pageCount = session.pagination.pageCount
            logger.info(
                "pricing.search.completed",
                fields: fields + [.init("result_count", object: appendedCount, privacy: .public)]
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

    package func cancel() {
        pageRequest.cancel()
        searchRequest.cancel()
    }

    package func clear() {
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
