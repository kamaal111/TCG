import Foundation
import KamaalLogger
import SwiftUI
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
    var showsInitialLoading: Bool { !hasLoaded && (!failed || isLoading) }
    var canLoadMore: Bool { failed || pages.pagination.nextCursor != nil }
    var showsEmpty: Bool { entries.isEmpty && !canLoadMore && !isLoading }
    var nextCursor: String? { retryFromStart ? nil : pages.pagination.nextCursor }
    var nextScrollPage: TCGScrollPageID<UUID>? {
        guard !isLoading, !failed, let pageScope, let nextCursor else { return nil }
        return .init(scope: pageScope, cursor: nextCursor)
    }

    func listData(
        failureTitle: Text,
        nextPage: @escaping () -> TCGScrollPageID<UUID>?,
        loadMore: @escaping () async -> Void
    ) -> TCGCollectionListData<Entry, TCGScrollPageID<UUID>> {
        .init(
            items: entries,
            pagination: .init(
                status: .init(
                    hasContinuation: nextCursor != nil,
                    isLoading: isLoading && !showsInitialLoading,
                    errorDescription: nil,
                    loadingTitle: nil,
                    failureTitle: failed && !isLoading ? failureTitle : nil
                ),
                nextPage: nextPage,
                loadMore: loadMore
            )
        )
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
    ) -> SetPageOutcome {
        guard requestID == id else { return .discarded }
        requestID = nil
        guard !Task.isCancelled else { return .discarded }
        switch result {
        case .success(let loaded):
            var updated = replacing ? Self.emptyPages() : pages
            guard updated.append(loaded.value.entries, nextCursor: loaded.value.nextCursor) else {
                failed = true
                retryFromStart = true
                return .invalidPagination
            }
            pages = updated
            if replacing {
                pageScope = id
                firstPageID = loaded.id
            }
            failed = false
            retryFromStart = false
            return .applied(count: updated.rows.count, source: loaded.source)
        case .failure(let error):
            failed = true
            if case .invalidRequest = error {
                retryFromStart = true
            } else {
                retryFromStart = replacing
            }
            return .failed(error)
        }
    }

    private static func emptyPages() -> CursorPages<Entry, Entry.ID> {
        .init(rows: [], pagination: .init(nextCursor: nil, visitedCursors: [], pageCount: 0), identity: \.id)
    }
}

enum SetPageOutcome {
    case applied(count: Int, source: CursorPageSource)
    case discarded
    case invalidPagination
    case failed(CatalogSetsError)

    func log(to logger: KamaalLogger, fields: [LogField]) {
        switch self {
        case .applied(let count, let source):
            logger.info(
                "sets.page.applied",
                fields: fields + [
                    .init("source", source.rawValue, privacy: .public),
                    .init("result_count", object: count, privacy: .public),
                ]
            )
        case .discarded:
            logger.info("sets.page.cancelled", fields: fields)
        case .invalidPagination:
            logger.warning(
                "sets.page.failed",
                fields: fields + [.init("reason", "invalid_pagination", privacy: .public)]
            )
        case .failed(let error):
            let reason =
                switch error {
                case .invalidRequest: "invalid_request"
                case .unauthorized: "unauthorized"
                case .notFound: "not_found"
                case .unavailable: "unavailable"
                }
            logger.warning("sets.page.failed", fields: fields + [.init("reason", reason, privacy: .public)])
        }
    }
}
