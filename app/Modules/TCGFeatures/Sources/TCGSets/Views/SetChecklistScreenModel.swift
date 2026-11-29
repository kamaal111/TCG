import Foundation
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
        let result = await sets.checklist(for: destination, filter: request.filter, cursor: cursor, force: force)
        if page.finish(id, result: result.map { $0.map(\.cards) }, replacing: cursor == nil),
            case .success(let data) = result
        {
            summary = data.value.set
        }
    }
}
