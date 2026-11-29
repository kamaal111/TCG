import Foundation
import TCGCache
import TCGClient
import TCGDesignSystem
import TCGListSupport

struct SetPageState<Entry: Identifiable & Sendable> {
    private var pages = Self.emptyPages()
    private var requestID: UUID?
    private var pageScope: UUID?
    private(set) var firstPageID: UUID?
    private(set) var failed = false
    private var retryFromStart = false

    var entries: [Entry] { pages.rows }
    var isLoading: Bool { requestID != nil }
    var hasLoaded: Bool { pages.pagination.pageCount > 0 }
    var canLoadMore: Bool { failed || pages.pagination.nextCursor != nil }
    var nextCursor: String? { retryFromStart ? nil : pages.pagination.nextCursor }
    var nextScrollPage: TCGScrollPageID<UUID>? {
        guard !isLoading, !failed, let pageScope, let nextCursor else { return nil }
        return .init(scope: pageScope, cursor: nextCursor)
    }

    mutating func begin() -> UUID {
        let id = UUID()
        requestID = id
        return id
    }

    @discardableResult
    mutating func finish(
        _ id: UUID,
        result: Result<CachedCursorPage<CatalogSetPage<Entry>>, CatalogSetsError>,
        replacing: Bool
    ) -> Bool {
        guard requestID == id else { return false }
        requestID = nil
        guard !Task.isCancelled else { return false }
        switch result {
        case .success(let loaded):
            var updated = replacing ? Self.emptyPages() : pages
            guard updated.append(loaded.value.entries, nextCursor: loaded.value.nextCursor) else {
                failed = true
                retryFromStart = true
                return false
            }
            pages = updated
            if replacing {
                pageScope = id
                firstPageID = loaded.id
            }
            failed = false
            retryFromStart = false
            return true
        case .failure(.invalidRequest):
            failed = true
            retryFromStart = true
            return false
        case .failure:
            failed = true
            retryFromStart = replacing
            return false
        }
    }

    private static func emptyPages() -> CursorPages<Entry, Entry.ID> {
        .init(rows: [], pagination: .init(nextCursor: nil, visitedCursors: [], pageCount: 0), identity: \.id)
    }
}
