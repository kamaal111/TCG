import Foundation
import KamaalLogger
import Observation
import TCGCache
import TCGClient
import TCGDesignSystem

@MainActor
@Observable
final class SetChecklistScreenModel {
    struct Request: Hashable {
        let filter: CatalogChecklistFilter
        let collectionRevision: Int
    }

    var filter: CatalogChecklistFilter = .all
    var selected: CatalogSetCard?
    private(set) var page = SetPageState<CatalogSetCard>()
    private(set) var summary: CatalogSetSummary?
    private var activeRequest: Request?
    private var loadedRequest: Request?
    private let destination: CatalogSetDestination

    init(destination: CatalogSetDestination) {
        self.destination = destination
    }

    func request(collectionRevision: Int) -> Request {
        .init(filter: filter, collectionRevision: collectionRevision)
    }

    func search(_ request: Request, using sets: TCGSets) async {
        await reload(request, using: sets, force: false)
    }

    func nextScrollPage(for request: Request) -> TCGScrollPageID<UUID>? {
        guard loadedRequest == request, filter == request.filter else { return nil }
        return page.nextScrollPage
    }

    func refresh(_ request: Request, using sets: TCGSets) async {
        await reload(request, using: sets, force: true)
    }

    private func reload(_ request: Request, using sets: TCGSets, force: Bool) async {
        sets.updateCollectionRevision(request.collectionRevision)
        let scope = TCGSets.Scope.checklist(
            game: destination.game,
            setID: destination.set.id,
            filter: request.filter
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
        if request.filter != activeRequest?.filter { page = .init() }
        if activeRequest != request { loadedRequest = nil }
        activeRequest = request
        await load(request, cursor: nil, force: force, using: sets)
        guard !Task.isCancelled, activeRequest == request else { return }
        loadedRequest = request
    }

    func loadMore(for request: Request, using sets: TCGSets) async {
        guard activeRequest == request, page.canLoadMore, !page.isLoading else { return }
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
        let result = await sets.checklist(for: destination, filter: request.filter, cursor: cursor, force: force)
        let outcome = page.finish(id, result: result.map { $0.map(\.cards) }, replacing: cursor == nil)
        if case .applied = outcome, case .success(let data) = result {
            summary = data.value.set
        }
        outcome.log(to: sets.logger, fields: fields)
    }
}
