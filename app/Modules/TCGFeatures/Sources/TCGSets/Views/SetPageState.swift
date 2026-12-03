import Foundation
import KamaalLogger
import SwiftUI
import TCGCache
import TCGClient
import TCGDesignSystem

struct SetPageState<Entry: Identifiable & Sendable> {
    typealias Read<Page: Sendable> = Result<
        TCGCollectionListSession<Entry, Entry.ID>.Loaded<CachedCursorPage<Page>>?, SetPageReadError
    >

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
            session: pages,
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

    func isCurrent(_ id: UUID) -> Bool { requestID == id }

    @MainActor
    func read<Page: Sendable>(
        replacing: Bool,
        rows: (Page) -> [Entry],
        nextCursor: (Page) -> String?,
        isCurrent: @MainActor () -> Bool,
        fetch: @MainActor (String?) async -> Result<CachedCursorPage<Page>, CatalogSetsError>
    ) async -> Read<Page> {
        await pages.read(
            replacing ? .refresh : .nextPage,
            rows: { rows($0.value) },
            nextCursor: { nextCursor($0.value) },
            invalidCursor: .invalidPagination,
            isCurrent: isCurrent,
            fetch: { cursor in await fetch(cursor).mapError(SetPageReadError.service) }
        )
    }

    @discardableResult
    mutating func finish<Page: Sendable>(
        _ id: UUID,
        result: Read<Page>,
        replacing: Bool
    ) -> SetPageOutcome {
        guard requestID == id else { return .discarded }
        requestID = nil
        guard !Task.isCancelled else { return .discarded }
        switch result {
        case .success(nil): return .discarded
        case .success(let loaded?):
            pages = loaded.pages
            if replacing {
                pageScope = id
                firstPageID = loaded.firstPage.id
            }
            failed = false
            retryFromStart = false
            return .applied(count: pages.rows.count, source: loaded.firstPage.source)
        case .failure(.invalidPagination):
            failed = true
            retryFromStart = true
            return .invalidPagination
        case .failure(.service(let error)):
            failed = true
            if case .invalidRequest = error {
                retryFromStart = true
            } else {
                retryFromStart = replacing
            }
            return .failed(error)
        }
    }

    private static func emptyPages() -> TCGCollectionListSession<Entry, Entry.ID> {
        .init(rows: [], pagination: .init(nextCursor: nil, visitedCursors: [], pageCount: 0), identity: \.id)
    }
}

enum SetPageReadError: Error {
    case invalidPagination
    case service(CatalogSetsError)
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
