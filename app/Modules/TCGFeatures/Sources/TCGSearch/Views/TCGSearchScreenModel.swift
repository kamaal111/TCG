//
//  TCGSearchScreenModel.swift
//  TCGFeatures
//

import Foundation
import KamaalExtensions
import Observation
import SwiftUI
import TCGCardDetails
import TCGClient
import TCGDesignSystem
import TCGListCore
import TCGListSupport
import TCGSearchCore

@MainActor
@Observable
final class TCGSearchScreenModel {
    enum PokemonFilter: Equatable {
        case illustrator
        case languages(Set<ClientCardLanguage>)
    }

    private(set) var pendingPokemonFilter: PokemonFilter?

    var query = ""
    var hasQuery: Bool { !query.trimmingByWhitespacesAndNewLines.isEmpty }
    var mode: ClientCardSearchMode = .card {
        didSet {
            if mode != oldValue { rarity = .init(labels: []) }
        }
    }
    var rarity = CardFilterSelection(labels: [])
    var setNames: Set<String> = []
    var game: ClientCardGame? {
        didSet {
            if game != oldValue { rarity = .init(labels: []) }
            if gameSelection.searchGame != game { gameSelection.searchGame = game }
            languages = loadLanguages(for: game)
            if game != .pokemon { mode = .card }
        }
    }
    var languages: Set<ClientCardLanguage> = [] {
        didSet {
            if ClientCardLanguage.normalized(languages, for: game)
                != ClientCardLanguage.normalized(oldValue, for: game)
            {
                rarity = .init(labels: [])
            }
            if let game {
                preferences?.set(languages.map(\.rawValue).sorted(), forKey: Self.preferenceKey(for: game))
            }
        }
    }

    @ObservationIgnored private let preferences: UserDefaults?

    let gameSelection: TCGGameSelection
    var presentedDetail: CardVariantGroup?
    var presentedImage: CardVariantGroup?
    var pendingAddedPrintingKey: String?
    var acquiredPrintingKey: String?
    var wishlistFeedback: WishlistFeedback?
    private(set) var toast: Toast?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    var isSearchFocused = false
    @ObservationIgnored private var candidate: (query: String, game: ClientCardGame?, mode: ClientCardSearchMode)?
    @ObservationIgnored private var revision = UUID()
    @ObservationIgnored private let debounce: Duration

    init(preferences: UserDefaults?, debounce: Duration, gameSelection: TCGGameSelection) {
        self.preferences = preferences
        self.debounce = debounce
        self.gameSelection = gameSelection
        game = gameSelection.searchGame
        languages = loadLanguages(for: game)
    }

    private static func preferenceKey(for game: ClientCardGame) -> String {
        "TCGSearch.languages.\(game.rawValue)"
    }

    private func loadLanguages(for game: ClientCardGame?) -> Set<ClientCardLanguage> {
        guard let game, let codes = preferences?.stringArray(forKey: Self.preferenceKey(for: game)) else { return [] }
        let parsed = codes.map(ClientCardLanguage.init(rawValue:))
        guard parsed.count == codes.count else { return [] }
        let selection = Set(parsed)
        guard selection.isSubset(of: Set(ClientCardLanguage.supported(for: game))) else { return [] }
        return selection
    }

    func checkAcquiredPrinting() {
        acquiredPrintingKey = pendingAddedPrintingKey
        pendingAddedPrintingKey = nil
    }

    func showDetails(of group: CardVariantGroup) {
        presentedDetail = group
    }

    func exploreImage(of group: CardVariantGroup) {
        guard group.hasArtwork else { return }
        presentedImage = group
    }

    func updateQuery(_ value: String, using search: TCGSearch) {
        let previousQuery = query.trimmingByWhitespacesAndNewLines
        let normalizedQuery = value.trimmingByWhitespacesAndNewLines
        if previousQuery == normalizedQuery {
            query = value
            return
        }
        if value.trimmingByWhitespacesAndNewLines.isEmpty {
            finishEditing(using: search)
        }
        setNames = []
        query = value
        scheduleSearch(using: search)
    }

    func updateMode(_ value: ClientCardSearchMode, using search: TCGSearch) {
        guard mode != value else { return }
        if game == nil, value == .illustrator {
            pendingPokemonFilter = .illustrator
            return
        }
        finishEditing(using: search)
        mode = game == .pokemon ? value : .card
        setNames = []
        scheduleSearch(using: search)
    }

    func updateGame(_ value: ClientCardGame?, using search: TCGSearch) {
        guard value != game else { return }
        pendingPokemonFilter = nil
        finishEditing(using: search)
        setNames = []
        search.clear()
        game = value
        scheduleSearch(using: search)
    }

    func updateLanguages(_ value: Set<ClientCardLanguage>, using search: TCGSearch) {
        if game == nil, !value.isEmpty {
            pendingPokemonFilter = .languages(value)
            return
        }
        if ClientCardLanguage.normalized(value, for: game) == ClientCardLanguage.normalized(languages, for: game) {
            if value != languages { languages = value }
            return
        }
        finishEditing(using: search)
        setNames = []
        languages = value
        scheduleSearch(using: search)
    }

    func confirmPokemonFilter(_ filter: PokemonFilter, using search: TCGSearch) {
        pendingPokemonFilter = nil
        guard game == nil else { return }
        finishEditing(using: search)
        setNames = []
        search.clear()
        game = .pokemon
        switch filter {
        case .illustrator: mode = .illustrator
        case .languages(let selection): languages = selection
        }
        scheduleSearch(using: search)
    }

    func cancelPokemonFilter() {
        pendingPokemonFilter = nil
    }

    func updateRarity(_ value: CardFilterSelection, using search: TCGSearch) {
        guard rarity != value else { return }
        rarity = value
        scheduleSearch(using: search)
    }

    func availableSetNames(using search: TCGSearch) -> [String] {
        search.results
            .reduce(Set<String>()) { partialResult, card in
                guard let setName = card.setName else { return partialResult }

                var result = partialResult
                result.insert(setName)

                return result
            }
            .union(setNames)
            .sorted()
    }

    func filteredResults(using search: TCGSearch) -> [PricedCard] {
        guard !setNames.isEmpty else { return search.results }
        return search.results.filter { card in
            guard let name = card.setName else { return false }
            return setNames.contains(name)
        }
    }

    func listData(
        using search: TCGSearch,
        isVisible: @escaping () -> Bool
    ) -> TCGCollectionListData<CardVariantGroup, TCGScrollPageID<UUID>> {
        let items = resultGroups(using: search)
        guard hasQuery else { return .init(items: items) }
        return .init(
            session: TCGCollectionListSession(rows: items, identity: \.id),
            pagination: .init(
                status: .init(
                    hasContinuation: search.nextCursor != nil,
                    isLoading: search.isLoadingNextPage,
                    errorDescription: nil,
                    failureTitle: search.didFailToLoadNextPage ? Text("Couldn't load more cards", bundle: .module) : nil
                ),
                nextPage: { isVisible() ? search.nextScrollPage : nil },
                load: { page in await search.loadNextPage(page.cursor, retry: false) },
                retry: {
                    guard let cursor = search.nextCursor else { return }
                    await search.loadNextPage(cursor, retry: true)
                }
            )
        )
    }

    func showsNoResults(using search: TCGSearch) -> Bool {
        !search.isSearching && search.hasSearched && search.results.isEmpty && search.nextCursor == nil
    }

    func resultGroups(using search: TCGSearch) -> [CardVariantGroup] {
        CardVariantGroup.group(filteredResults(using: search))
    }

    func resumeSearchIfNeeded(using search: TCGSearch) {
        guard !search.hasSearched else { return }
        guard !search.isSearching else { return }
        scheduleSearch(using: search)
    }

    func scheduleSearch(using search: TCGSearch) {
        let pricingQuery = pricingRequest
        invalidateSearch(pricingQuery, using: search)
        guard pricingQuery.query.count >= 2 else { return }

        let request = SearchRequest(
            pricingQuery: pricingQuery,
            revision: revision,
            recordImmediately: false
        )
        searchTask = Task {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            await performSearch(request, using: search)
        }
    }

    func performSearch(using search: TCGSearch) async {
        let pricingQuery = pricingRequest
        invalidateSearch(pricingQuery, using: search)
        guard pricingQuery.query.count >= 2 else { return }
        let request = SearchRequest(
            pricingQuery: pricingQuery,
            revision: revision,
            recordImmediately: true
        )
        await performSearch(request, using: search)
    }

    func selectHistory(_ entry: TCGSearchHistoryEntry, using search: TCGSearch) async {
        finishEditing(using: search)
        if mode != entry.mode || game != entry.game
            || query.trimmingByWhitespacesAndNewLines != entry.query
        {
            setNames = []
        }
        query = entry.query
        if game != entry.game { game = entry.game }
        mode = entry.mode
        isSearchFocused = false
        await performSearch(using: search)
    }

    func finishEditing(using search: TCGSearch) {
        if let candidate {
            search.history.record(query: candidate.query, game: candidate.game, mode: candidate.mode)
        }
        candidate = nil
        revision = UUID()
        searchTask?.cancel()
        searchTask = nil
        // Invalidate responses still in flight without discarding the displayed cards.
        search.cancel()
    }

    func removeHistory(_ entry: TCGSearchHistoryEntry, using search: TCGSearch) {
        if let candidate {
            if candidate.game == entry.game && candidate.mode == entry.mode
                && candidate.query.caseInsensitiveCompare(entry.query) == .orderedSame
            {
                self.candidate = nil
            }
        }
        search.history.remove(entry)
    }

    func clearHistory(using search: TCGSearch) {
        candidate = nil
        search.history.clear(game: game)
    }

    private var pricingRequest: PricingSearchQuery {
        .init(
            game: game,
            query: query.trimmingByWhitespacesAndNewLines,
            languages: languages,
            mode: game != .onePiece && mode == .card ? .all : mode,
            cursor: nil,
            rarity: rarity
        )
    }

    private func invalidateSearch(_ request: PricingSearchQuery, using search: TCGSearch) {
        revision = UUID()
        candidate = nil
        searchTask?.cancel()
        searchTask = nil
        let identity = TCGSearch.SearchIdentity(request)
        if identity.query.count < 2 || identity != search.completedSearch {
            search.clear()
        } else {
            search.cancel()
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        toastTask = nil
        toast = nil
    }

    private struct SearchRequest {
        let pricingQuery: PricingSearchQuery
        let revision: UUID
        let recordImmediately: Bool
    }

    private func performSearch(_ request: SearchRequest, using search: TCGSearch) async {
        let query = request.pricingQuery
        let result = await search.searchWithOutcome(query)
        guard request.revision == revision else { return }
        guard !Task.isCancelled else { return }
        switch result {
        case .failure(let failure): show(failure)
        case .success(let applied):
            guard applied else { return }
            dismissToast()
            guard !search.results.isEmpty else { return }
            candidate = (query.query, query.game, mode)
            if request.recordImmediately {
                search.history.record(query: query.query, game: query.game, mode: mode)
                candidate = nil
            }
        }
    }

    func show(_ error: TCGSearchOperationError) {
        toastTask?.cancel()
        toast = Toast(title: String(localized: "Search error", bundle: .module), message: error.errorDescription)
        toastTask = Task {
            try? await Task.sleep(for: ModuleConfig.toastDismissalDelay)
            guard !Task.isCancelled else { return }
            toast = nil
        }
    }
}
