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
        let filter: CatalogChecklistFilter
        let order: CatalogChecklistOrder
        let rarity: CardFilterSelection
        let collectionRevision: Int
    }

    var filter: CatalogChecklistFilter = .all
    var order: CatalogChecklistOrder = .ascending
    var rarity = CardFilterSelection(labels: [])
    private(set) var availableRarities: Set<String> = []
    var selected: CatalogSetCard?
    private(set) var page = SetPageState<CatalogSetCard>()
    private(set) var summary: CatalogSetSummary?
    private var activeRequest: Request?
    private var loadedRequest: Request?
    private let destination: CatalogSetDestination

    var showsEmpty: Bool { page.showsEmpty }

    init(destination: CatalogSetDestination) {
        self.destination = destination
    }

    func request(collectionRevision: Int) -> Request {
        .init(filter: filter, order: order, rarity: rarity, collectionRevision: collectionRevision)
    }

    func listData(
        using sets: TCGSets,
        request: @escaping () -> Request,
        isVisible: @escaping () -> Bool
    ) -> TCGCollectionListData<CatalogSetCard, TCGScrollPageID<UUID>> {
        page.listData(
            failureTitle: Text("Couldn't load checklist", bundle: .module),
            nextPage: { isVisible() ? self.nextScrollPage(for: request()) : nil },
            loadMore: { await self.loadMore(for: request(), using: sets) }
        )
    }

    func search(_ request: Request, using sets: TCGSets) async {
        await reload(request, using: sets, force: false)
    }

    func nextScrollPage(for request: Request) -> TCGScrollPageID<UUID>? {
        guard loadedRequest == request, filter == request.filter, order == request.order, rarity == request.rarity
        else { return nil }
        return page.nextScrollPage
    }

    func refresh(_ request: Request, using sets: TCGSets) async {
        await reload(request, using: sets, force: true)
    }

    private func reload(_ request: Request, using sets: TCGSets, force: Bool) async {
        sets.updateCollectionRevision(request.collectionRevision)
        let scope = TCGSets.Scope.checklist(
            for: destination,
            filter: request.filter,
            order: request.order,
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
        if request.filter != activeRequest?.filter || request.order != activeRequest?.order
            || request.rarity != activeRequest?.rarity
        {
            page = .init()
        }
        if activeRequest != request { loadedRequest = nil }
        activeRequest = request
        await load(request, cursor: nil, force: force, using: sets)
        guard !Task.isCancelled, activeRequest == request else { return }
        loadedRequest = request
    }

    func loadMore(for request: Request, using sets: TCGSets) async {
        guard activeRequest == request, filter == request.filter, order == request.order, rarity == request.rarity,
            page.canLoadMore, !page.isLoading
        else { return }
        await load(request, cursor: page.nextCursor, force: page.nextCursor == nil, using: sets)
    }

    private func load(_ request: Request, cursor: String?, force: Bool, using sets: TCGSets) async {
        let id = page.begin()
        let fields: [LogField] = [
            .init("operation", "sets.checklist", privacy: .public),
            .init("attempt_id", id.uuidString, privacy: .public),
            .init("game", destination.game.rawValue, privacy: .public),
            .init("filter", request.filter.rawValue, privacy: .public),
            .init("page", cursor == nil ? "first" : "next", privacy: .public),
        ]
        sets.logger.info("sets.page.started", fields: fields)
        let result = await sets.checklist(
            for: destination,
            filter: request.filter,
            order: request.order,
            rarity: request.rarity,
            cursor: cursor,
            force: force
        )
        guard filter == request.filter, order == request.order, rarity == request.rarity else {
            SetPageOutcome.discarded.log(to: sets.logger, fields: fields)
            return
        }
        let outcome = page.finish(id, result: result.map { $0.map(\.cards) }, replacing: cursor == nil)
        if case .applied = outcome, case .success(let data) = result {
            summary = data.value.set
            if let choices = data.value.availableRarities { availableRarities = choices }
        }
        outcome.log(to: sets.logger, fields: fields)
    }
}
