import Foundation
import KamaalLogger
import Observation
import SwiftUI
import TCGCache
import TCGClient
import TCGDesignSystem

@MainActor
@Observable
final class SetChecklistScreenModel {
    struct Request: Hashable {
        let query: String?
        let filter: CatalogChecklistFilter
        let sort: CardListSort
        let rarity: CardFilterSelection
        let collectionRevision: Int
    }

    var query = ""
    var filter: CatalogChecklistFilter = .all
    var order: CatalogChecklistOrder {
        get { sets.checklistOrder }
        set { sets.checklistOrder = newValue }
    }

    // Price and name choices are session-only. The collector-number preference stays saved.
    private var cardSort: CardListSort?
    var resultOrder: CardListSort {
        get { cardSort ?? order.sort }
        set {
            if let collectorOrder = CatalogChecklistOrder(sort: newValue) {
                cardSort = nil
                order = collectorOrder
            } else {
                cardSort = newValue
            }
        }
    }

    var rarity = CardFilterSelection(labels: [])
    private(set) var availableRarities: Set<String> = []
    var selected: CatalogSetCard?
    private(set) var page = SetPageState<CatalogSetCard>()
    private(set) var summary: CatalogSetSummary?
    private var activeRequest: Request?
    private var loadedRequest: Request?
    let destination: CatalogSetDestination
    private let sets: TCGSets
    private let debounce: Duration

    var showsEmpty: Bool { page.showsEmpty }

    init(destination: CatalogSetDestination, sets: TCGSets, debounce: Duration) {
        self.destination = destination
        self.sets = sets
        self.debounce = debounce
    }

    func request(collectionRevision: Int) -> Request {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return .init(
            query: trimmedQuery.isEmpty ? nil : trimmedQuery,
            filter: filter,
            sort: resultOrder,
            rarity: rarity,
            collectionRevision: collectionRevision
        )
    }

    func listData(
        request: @escaping () -> Request,
        isVisible: @escaping () -> Bool
    ) -> TCGCollectionListData<CatalogSetCard, TCGScrollPageID<UUID>> {
        page.listData(
            failureTitle: Text("Couldn't load checklist", bundle: .module),
            nextPage: { isVisible() ? self.nextScrollPage(for: request()) : nil },
            loadMore: { await self.loadMore(for: request()) }
        )
    }

    func search(_ request: Request) async {
        await reload(request, force: false)
    }

    func nextScrollPage(for request: Request) -> TCGScrollPageID<UUID>? {
        guard loadedRequest == request, hasCurrentInputs(request) else { return nil }
        return page.nextScrollPage
    }

    func refresh(_ request: Request) async {
        await reload(request, force: true)
    }

    private func hasCurrentInputs(_ request: Request) -> Bool {
        self.request(collectionRevision: request.collectionRevision) == request
    }

    private func reload(_ request: Request, force: Bool) async {
        guard !Task.isCancelled, hasCurrentInputs(request) else { return }
        sets.updateCollectionRevision(request.collectionRevision)
        let scope = TCGSets.Scope.checklist(
            for: destination,
            query: request.query,
            filter: request.filter,
            sort: request.sort,
            rarity: request.rarity
        )
        if !force, activeRequest == request, let firstPageID = page.firstPageID,
            sets.freshFirstPageID(for: scope) == firstPageID
        {
            sets.logger.info(
                "sets.page.reused",
                fields: [
                    .init("operation", "sets.checklist", privacy: .public),
                    .init("filter", request.filter.rawValue, privacy: .public),
                    .init("source", "cache", privacy: .public),
                    .init("result_count", object: page.entries.count, privacy: .public),
                ]
            )
            return
        }
        let queryChanged = request.query != activeRequest?.query
        if queryChanged || request.filter != activeRequest?.filter
            || request.rarity != activeRequest?.rarity || request.sort != activeRequest?.sort
        {
            page = .init()
        }
        if activeRequest != request { loadedRequest = nil }
        activeRequest = request
        if !force, queryChanged, request.query != nil {
            try? await Task.sleep(for: debounce)
        }
        guard !Task.isCancelled, activeRequest == request, hasCurrentInputs(request) else { return }
        await load(request, cursor: nil, force: force)
        guard !Task.isCancelled, activeRequest == request else { return }
        loadedRequest = request
    }

    func loadMore(for request: Request) async {
        guard activeRequest == request, hasCurrentInputs(request),
            page.canLoadMore, !page.isLoading
        else { return }
        await load(request, cursor: page.nextCursor, force: page.nextCursor == nil)
    }

    private func load(_ request: Request, cursor: String?, force: Bool) async {
        let id = page.begin()
        let fields: [LogField] = [
            .init("operation", "sets.checklist", privacy: .public),
            .init("attempt_id", id.uuidString, privacy: .public),
            .init("game", destination.game.rawValue, privacy: .public),
            .init("filter", request.filter.rawValue, privacy: .public),
            .init("page", cursor == nil ? "first" : "next", privacy: .public),
        ]
        sets.logger.info("sets.page.started", fields: fields)
        let result = await page.read(
            replacing: cursor == nil,
            rows: \.cards.entries,
            nextCursor: \.cards.nextCursor,
            isCurrent: { self.activeRequest == request && self.hasCurrentInputs(request) && self.page.isCurrent(id) },
            fetch: { cursor in
                await self.sets.checklist(
                    for: self.destination,
                    query: request.query,
                    filter: request.filter,
                    sort: request.sort,
                    rarity: request.rarity,
                    cursor: cursor,
                    force: force
                )
            }
        )
        guard activeRequest == request, hasCurrentInputs(request) else {
            SetPageOutcome.discarded.log(to: sets.logger, fields: fields)
            return
        }
        let outcome = page.finish(id, result: result, replacing: cursor == nil)
        if case .applied = outcome, case .success(let loaded?) = result {
            let data = loaded.firstPage
            summary = data.value.set
            if let choices = data.value.availableRarities { availableRarities = choices }
        }
        outcome.log(to: sets.logger, fields: fields)
    }
}
