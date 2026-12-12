import Foundation
import KamaalLogger
import Observation
import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGDomain
import TCGListCore

@MainActor
@Observable
final class TCGSetsScreenModel {
    typealias Section = CatalogSetListSection

    struct Request: Hashable {
        let game: ClientCardGame
        let query: String
        let collectionRevision: Int
        let options: ListOptions

        var flatSection: Section? { options.isEmpty ? nil : .allSets }
    }

    var query = ""
    var options = ListOptions()
    private var languageGame: ClientCardGame?

    func languages(for game: ClientCardGame) -> Set<String> {
        languageGame == game ? options[ClientCardLanguage.selectionKey] : []
    }

    func setLanguages(_ languages: Set<String>, for game: ClientCardGame) {
        languageGame = game
        options[ClientCardLanguage.selectionKey] = languages
    }

    func resetLanguages(for game: ClientCardGame) {
        if languageGame != game {
            setLanguages([], for: game)
        }
    }

    var showsMySets: Bool {
        let progress = page(for: .inProgress)
        return !progress.entries.isEmpty || progress.canLoadMore
            || (progress.showsInitialLoading && !page(for: .all).showsInitialLoading)
    }

    var showsOtherSets: Bool {
        let other = page(for: .all)
        return !other.hasLoaded || !other.showsEmpty || showsNoSets
    }

    var showsNoSets: Bool {
        let mySets = page(for: .inProgress)
        let otherSets = page(for: .all)
        return mySets.hasLoaded && mySets.showsEmpty && otherSets.hasLoaded && otherSets.showsEmpty
    }

    private var pages: [Section: SetPageState<CatalogSetSummary>] = [:]
    private var activeRequest: Request?
    private var loadedRequest: Request?
    @ObservationIgnored private let debounce: Duration

    init(debounce: Duration) {
        self.debounce = debounce
    }

    func request(game: ClientCardGame, collectionRevision: Int) -> Request {
        var effective = options
        effective[ClientCardLanguage.selectionKey] = ClientCardLanguage.effectiveCodes(languages(for: game), for: game)
        return .init(
            game: game,
            query: query.trimmingCharacters(in: .whitespacesAndNewlines),
            collectionRevision: collectionRevision,
            options: effective
        )
    }

    func page(for section: Section) -> SetPageState<CatalogSetSummary> {
        pages[section] ?? .init()
    }

    func showsEmptyState(for section: Section, grouped: Bool) -> Bool {
        if grouped { return section == .all && showsNoSets }
        let currentPage = page(for: section)
        return currentPage.hasLoaded && currentPage.showsEmpty
    }

    func listData(
        for section: Section,
        using sets: TCGSets,
        request: @escaping () -> Request,
        isVisible: @escaping () -> Bool
    ) -> TCGCollectionListData<CatalogSetSummary, TCGScrollPageID<UUID>> {
        let currentPage = page(for: section)
        return currentPage.listData(
            failureTitle: Text("Couldn't load sets", bundle: .module),
            nextPage: { isVisible() ? self.nextScrollPage(section, for: request()) : nil },
            loadMore: { await self.loadMore(section, for: request(), using: sets) }
        )
    }

    func nextScrollPage(_ section: Section, for request: Request) -> TCGScrollPageID<UUID>? {
        guard loadedRequest == request else { return nil }
        return page(for: section).nextScrollPage
    }

    func search(_ request: Request, using sets: TCGSets) async {
        await reload(request, using: sets, force: false)
    }

    func refresh(_ request: Request, using sets: TCGSets) async {
        await reload(request, using: sets, force: true)
    }

    func loadMore(_ section: Section, for request: Request, using sets: TCGSets) async {
        guard request == activeRequest else { return }
        let page = page(for: section)
        guard page.canLoadMore, !page.isLoading else { return }
        await load(section, request: request, cursor: page.nextCursor, force: page.nextCursor == nil, using: sets)
    }

    private func reload(_ request: Request, using sets: TCGSets, force: Bool) async {
        guard !Task.isCancelled else { return }
        sets.updateCollectionRevision(request.collectionRevision)
        let sameRequest = activeRequest == request
        let debounce = !force && !request.query.isEmpty && activeRequest?.query != request.query
        if request.game != activeRequest?.game || request.query != activeRequest?.query
            || request.options != activeRequest?.options
        {
            pages = [:]
        }
        if !sameRequest { loadedRequest = nil }
        activeRequest = request
        if debounce { try? await Task.sleep(for: self.debounce) }
        guard !Task.isCancelled, activeRequest == request else { return }
        if let section = request.flatSection {
            await loadFirstPage(section, request: request, using: sets, force: force, sameRequest: sameRequest)
        } else {
            async let all: Void = loadFirstPage(
                .all,
                request: request,
                using: sets,
                force: force,
                sameRequest: sameRequest
            )
            async let inProgress: Void = loadFirstPage(
                .inProgress,
                request: request,
                using: sets,
                force: force,
                sameRequest: sameRequest
            )
            _ = await (all, inProgress)
        }
        guard !Task.isCancelled, activeRequest == request else { return }
        loadedRequest = request
    }

    private func loadFirstPage(
        _ section: Section,
        request: Request,
        using sets: TCGSets,
        force: Bool,
        sameRequest: Bool
    ) async {
        guard !Task.isCancelled, activeRequest == request else { return }
        let scope = TCGSets.Scope.list(
            game: request.game,
            query: request.query,
            section: section,
            options: request.options
        )
        if !force, sameRequest, let firstPageID = page(for: section).firstPageID,
            sets.freshFirstPageID(for: scope) == firstPageID
        {
            sets.logger.info(
                "sets.page.reused",
                fields: [
                    .init("operation", "sets.list", privacy: .public),
                    .init("section", section.rawValue, privacy: .public),
                    .init("source", "cache", privacy: .public),
                    .init("result_count", object: page(for: section).entries.count, privacy: .public),
                ]
            )
            return
        }
        await load(section, request: request, cursor: nil, force: force, using: sets)
    }

    private func load(
        _ section: Section,
        request: Request,
        cursor: String?,
        force: Bool,
        using sets: TCGSets
    ) async {
        let id = pages[section, default: .init()].begin()
        let fields: [LogField] = [
            .init("operation", "sets.list", privacy: .public),
            .init("attempt_id", id.uuidString, privacy: .public),
            .init("game", request.game.rawValue, privacy: .public),
            .init("section", section.rawValue, privacy: .public),
            .init("page", cursor == nil ? "first" : "next", privacy: .public),
        ]
        sets.logger.info("sets.page.started", fields: fields)
        let currentPage = page(for: section)
        let result = await currentPage.read(
            replacing: cursor == nil,
            rows: \.entries,
            nextCursor: \.nextCursor,
            isCurrent: { self.activeRequest == request && self.pages[section]?.isCurrent(id) == true },
            fetch: { cursor in
                await sets.list(
                    game: request.game,
                    query: request.query,
                    section: section,
                    options: request.options,
                    cursor: cursor,
                    force: force
                )
            }
        )
        let outcome = pages[section]?.finish(id, result: result, replacing: cursor == nil) ?? .discarded
        outcome.log(to: sets.logger, fields: fields)
    }
}
