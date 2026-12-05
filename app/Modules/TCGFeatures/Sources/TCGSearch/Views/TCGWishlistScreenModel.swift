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
    private typealias Pages = TCGCollectionListSession<PricedCard, String>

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
            session: currentPages,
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
    private var pagination = TCGCollectionCursor(nextCursor: nil, visitedCursors: [], pageCount: 0)
    private var paginationScope: UUID?
    @ObservationIgnored private var requestID = UUID()
    @ObservationIgnored private var activeFilters: CardListFilters?
    @ObservationIgnored private var context: TCGWishlist.ReadContext?
    @ObservationIgnored private var checkedAt: Date?
    @ObservationIgnored private var currency: Currency?
    @ObservationIgnored private var snapshotVersion: UUID?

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
            .nextPage,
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
        await load(
            failedCursor == nil ? .refresh : .nextPage,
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
            .refresh,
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
        pagination = TCGCollectionCursor(nextCursor: nil, visitedCursors: [], pageCount: 0)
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
        _ operation: Pages.Read,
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
        isLoading = true
        loadingCursor = operation == .nextPage ? cursor : nil
        defer {
            if requestID == id { invalidateRequest() }
        }

        func checkLoadContext() -> Bool {
            guard requestID == id, !Task.isCancelled, filterState.filters == filters else { return false }
            return wishlist.readContextAfterAccountSync() == context
        }

        if debounce { try? await Task.sleep(for: CardQueryConfiguration.queryDebounce) }
        guard checkLoadContext() else {
            wishlist.logger.info("wishlist.load.cancelled", fields: fields)
            return
        }

        let session = currentPages
        let result = await session.read(
            operation,
            rows: \.entries,
            nextCursor: \.nextCursor,
            invalidCursor: WishlistError.unavailable,
            isCurrent: checkLoadContext,
            fetch: { cursor in
                self.loadingCursor = cursor
                return await wishlist.page(.init(filters: filters, cursor: cursor))
            }
        )
        guard checkLoadContext() else {
            wishlist.logger.info("wishlist.load.cancelled", fields: fields)
            return
        }
        switch result {
        case .success(nil):
            wishlist.logger.info("wishlist.load.cancelled", fields: fields)
        case .success(let loaded?):
            let page = loaded.lastPage
            entries = loaded.pages.rows
            pagination = loaded.pages.pagination
            availableSetNames = page.availableSetNames
            availableIllustrators = page.availableIllustrators
            availableRarities = page.availableRarities
            hasLoaded = true
            error = nil
            failedCursor = nil
            if operation == .refresh {
                checkedAt = wishlist.now()
                paginationScope = id
            }
            let snapshot = TCGWishlist.Snapshot(
                filters: filters,
                availableSetNames: availableSetNames,
                availableIllustrators: availableIllustrators,
                availableRarities: availableRarities,
                entries: entries,
                pagination: pagination,
                checkedAt: checkedAt,
                currency: currency,
                version: UUID()
            )
            if wishlist.saveSnapshot(snapshot, replacing: snapshotVersion) { snapshotVersion = snapshot.version }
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
            failedCursor = operation == .nextPage ? loadingCursor : nil
        }
    }

    private static func identity(_ card: PricedCard) -> String {
        card.printingKey.map { "printing:\($0)" } ?? "card:\(card.id)"
    }
}
