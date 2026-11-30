import Foundation
import KamaalLogger
import Observation
import SwiftUI
import TCGCardDetails
import TCGClient
import TCGDesignSystem
import TCGListSupport
import TCGModels
import TCGWishlist

@MainActor
@Observable
final class TCGWishlistScreenModel {
    private typealias Pages = CursorPages<PricedCard, String>

    let filterState: CardListFilterState

    var showsEmptyWishlist: Bool { hasLoaded && cursor == nil && error == nil }
    var showsInitialLoading: Bool { entries.isEmpty && !hasLoaded && (error == nil || isLoading) }

    func listData(
        using wishlist: TCGWishlist?,
        isVisible: @escaping () -> Bool
    ) -> TCGCollectionListData<PricedCard, TCGScrollPageID<UUID>> {
        let failureTitle =
            error != nil && !isLoading && failedCursor == nil ? Text("Couldn't load wishlist", bundle: .module) : nil
        return .init(
            items: entries,
            pagination: .init(
                status: .init(
                    hasContinuation: cursor != nil,
                    isLoading: loadingCursor != nil,
                    errorDescription: isLoading ? nil : error?.localizedDescription,
                    failureTitle: failureTitle
                ),
                nextPage: { isVisible() ? self.nextScrollPage : nil },
                load: { _ in await self.loadNextPage(using: wishlist) },
                retry: { await self.retry(using: wishlist) }
            )
        )
    }

    var selected: PricedCard?
    var feedback: WishlistFeedback?
    private(set) var entries: [PricedCard] = []
    private(set) var hasLoaded = false
    private(set) var isLoading = false
    private(set) var error: WishlistError?
    private(set) var loadingCursor: String?
    private(set) var failedCursor: String?
    private(set) var availableSetNames: Set<String> = []
    private(set) var availableIllustrators: Set<String> = []
    private(set) var availableRarities: Set<String> = []
    private var pagination = CursorPagination(nextCursor: nil, visitedCursors: [], pageCount: 0)
    private var paginationScope: UUID?
    @ObservationIgnored private var requestID = UUID()
    @ObservationIgnored private var activeFilters: CardListFilters?
    @ObservationIgnored private var context: TCGWishlist.ReadContext?
    @ObservationIgnored private var checkedAt: Date?
    @ObservationIgnored private var currency: Currency?
    @ObservationIgnored private var snapshotVersion: UUID?
    @ObservationIgnored private var requestedDepth = 1

    var cursor: String? { pagination.nextCursor }
    var nextScrollPage: TCGScrollPageID<UUID>? {
        guard !isLoading, error == nil, activeFilters == filterState.filters, let paginationScope, let cursor else {
            return nil
        }
        return .init(scope: paginationScope, cursor: cursor)
    }

    init(preferences: UserDefaults?) {
        filterState = CardListFilterState(preferences: preferences, preferenceScope: .wishlist)
    }

    func search(using wishlist: TCGWishlist?, currency: Currency?) async {
        await reload(using: wishlist, currency: currency, force: false)
    }

    func refresh(using wishlist: TCGWishlist?, currency: Currency?) async {
        await reload(using: wishlist, currency: currency, force: true)
    }

    func loadNextPage(using wishlist: TCGWishlist?) async {
        guard let wishlist, cursor != nil, error == nil, !isLoading else { return }
        guard let context, wishlist.readContextAfterAccountSync() == context, let activeFilters,
            activeFilters == filterState.filters
        else { return }
        await load(
            from: currentPages,
            through: pagination.pageCount + 1,
            using: wishlist,
            context: context,
            filters: activeFilters,
            debounce: false
        )
    }

    func retry(using wishlist: TCGWishlist?) async {
        guard let wishlist, error != nil, !isLoading else { return }
        guard let context, wishlist.readContextAfterAccountSync() == context, let activeFilters,
            activeFilters == filterState.filters
        else {
            await refresh(using: wishlist, currency: currency)
            return
        }
        let pages =
            failedCursor == nil
            ? Pages(
                rows: [],
                pagination: .init(nextCursor: nil, visitedCursors: [], pageCount: 0),
                identity: Self.identity
            ) : currentPages
        await load(
            from: pages,
            through: requestedDepth,
            using: wishlist,
            context: context,
            filters: activeFilters,
            debounce: false
        )
    }

    func didRemove(_ card: PricedCard) {
        invalidateRequest()
        entries.removeAll { $0.printingKey == card.printingKey }
        feedback = WishlistFeedback(saved: false)
    }

    private var currentPages: Pages {
        Pages(rows: entries, pagination: pagination, identity: Self.identity)
    }

    private func reload(using wishlist: TCGWishlist?, currency: Currency?, force: Bool) async {
        guard let wishlist, let context = wishlist.readContextAfterAccountSync() else {
            resetList(keepingChoices: false)
            self.context = nil
            activeFilters = nil
            return
        }
        let filters = filterState.filters
        let debounce = !force && filters.query != nil && filters.query != activeFilters?.query
        if self.context != context || activeFilters != filters {
            resetList(keepingChoices: self.context == context && activeFilters?.game == filters.game)
        }
        self.context = context
        activeFilters = filters
        let snapshot = wishlist.snapshot(for: filters)
        snapshotVersion = snapshot?.version
        if let snapshot {
            entries = snapshot.entries
            pagination = snapshot.pagination
            paginationScope = snapshot.version
            availableSetNames = snapshot.availableSetNames ?? []
            availableIllustrators = snapshot.availableIllustrators ?? []
            availableRarities = snapshot.availableRarities ?? []
            let hasChoices = snapshot.availableSetNames != nil && snapshot.availableIllustrators != nil
            checkedAt = hasChoices && snapshot.currency == currency ? snapshot.checkedAt : nil
            hasLoaded = true
        } else {
            if entries.isEmpty { entries = wishlist.cachedRowsBeforeApplyingRarity(for: filters) }
            if self.currency != currency { checkedAt = nil }
        }
        self.currency = currency
        if CachedListLoad.restoreWithoutFetching(checkedAt: checkedAt, now: wishlist.now(), force: force) {
            invalidateRequest()
            error = nil
            failedCursor = nil
            wishlist.logger.info(
                "wishlist.load.completed",
                fields: [
                    .init("attempt_id", UUID().uuidString, privacy: .public),
                    .init("source", "cache", privacy: .public),
                    .init("result_count", object: entries.count, privacy: .public),
                ]
            )
            return
        }

        await load(
            from: Pages(
                rows: [],
                pagination: .init(nextCursor: nil, visitedCursors: [], pageCount: 0),
                identity: Self.identity
            ),
            through: max(1, pagination.pageCount),
            using: wishlist,
            context: context,
            filters: filters,
            debounce: debounce
        )
    }

    private func resetList(keepingChoices: Bool) {
        if !keepingChoices {
            availableSetNames = []
            availableIllustrators = []
            availableRarities = []
        }
        invalidateRequest()
        entries = []
        pagination = CursorPagination(nextCursor: nil, visitedCursors: [], pageCount: 0)
        paginationScope = nil
        checkedAt = nil
        snapshotVersion = nil
        failedCursor = nil
        hasLoaded = false
        error = nil
    }

    private func invalidateRequest() {
        requestID = UUID()
        isLoading = false
        loadingCursor = nil
    }

    private func load(
        from initial: Pages,
        through depth: Int,
        using wishlist: TCGWishlist,
        context: TCGWishlist.ReadContext,
        filters: CardListFilters,
        debounce: Bool
    ) async {
        let id = UUID()
        let fields: [LogField] = [
            .init("attempt_id", id.uuidString, privacy: .public),
            .init("source", "network", privacy: .public),
        ]
        wishlist.logger.info("wishlist.load.started", fields: fields)
        requestID = id
        requestedDepth = depth
        isLoading = true
        loadingCursor = initial.pagination.nextCursor
        var canPersist = true
        defer {
            if requestID == id { invalidateRequest() }
        }

        func checkLoadContext() -> Bool {
            guard requestID == id, !Task.isCancelled, filterState.filters == filters else { return false }
            return wishlist.readContextAfterAccountSync() == context
        }

        if debounce { try? await Task.sleep(for: .milliseconds(300)) }
        guard checkLoadContext() else {
            wishlist.logger.info("wishlist.load.cancelled", fields: fields)
            return
        }

        let result = await CachedListLoad.load(
            initial,
            through: depth,
            pagination: \.pagination,
            fetch: { pages in
                guard checkLoadContext() else {
                    return Result<Bool, WishlistError>.success(false)
                }
                let cursor = pages.pagination.nextCursor
                self.loadingCursor = cursor
                let result = await wishlist.page(.init(filters: filters, cursor: cursor))
                guard checkLoadContext() else {
                    return Result<Bool, WishlistError>.success(false)
                }
                switch result {
                case .failure(let error): return .failure(error)
                case .success(let page):
                    guard pages.append(page.entries, nextCursor: page.nextCursor) else { return .failure(.unavailable) }
                    self.availableSetNames = page.availableSetNames
                    self.availableIllustrators = page.availableIllustrators
                    self.availableRarities = page.availableRarities
                    return .success(true)
                }
            },
            publish: { pages, _ in
                guard checkLoadContext() else { return }
                self.entries = pages.rows
                self.pagination = pages.pagination
                self.hasLoaded = true
                self.error = nil
                self.failedCursor = nil
                if pages.pagination.pageCount == 1 {
                    self.checkedAt = wishlist.now()
                    self.paginationScope = id
                }

                let snapshot = TCGWishlist.Snapshot(
                    filters: filters,
                    availableSetNames: self.availableSetNames,
                    availableIllustrators: self.availableIllustrators,
                    availableRarities: self.availableRarities,
                    entries: pages.rows,
                    pagination: pages.pagination,
                    checkedAt: self.checkedAt,
                    currency: self.currency,
                    version: UUID()
                )
                if canPersist {
                    canPersist = wishlist.saveSnapshot(snapshot, replacing: self.snapshotVersion)
                    if canPersist { self.snapshotVersion = snapshot.version }
                }
            }
        )
        guard checkLoadContext() else {
            wishlist.logger.info("wishlist.load.cancelled", fields: fields)
            return
        }
        switch result {
        case .success:
            wishlist.logger.info(
                "wishlist.load.completed",
                fields: fields + [.init("result_count", object: entries.count, privacy: .public)]
            )
        case .failure(let error):
            wishlist.logger.warning(
                "wishlist.load.failed",
                fields: fields + [
                    .init("reason", TCGWishlist.logReason(error), privacy: .public),
                    .init("retained_count", object: entries.count, privacy: .public),
                ]
            )
            if error == .unauthorized {
                resetList(keepingChoices: false)
                wishlist.clearSnapshots()
            }
            self.error = error
            failedCursor = loadingCursor
        }
    }

    private static func identity(_ card: PricedCard) -> String {
        card.printingKey.map { "printing:\($0)" } ?? "card:\(card.id)"
    }
}
