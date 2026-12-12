public struct TCGCollectionCursor: Codable {
    public var nextCursor: String?
    public var visitedCursors: Set<String>
    public var pageCount: Int

    public init(nextCursor: String?, visitedCursors: Set<String>, pageCount: Int) {
        self.nextCursor = nextCursor
        self.visitedCursors = visitedCursors
        self.pageCount = pageCount
    }
}

/// Owns the committed rows and continuation for a paginated list.
/// Start a fresh session when the query or filters change.
public struct TCGCollectionListSession<Row, ID: Hashable> {
    public enum Read {
        case refresh
        case nextPage
    }

    public private(set) var rows: [Row]
    public private(set) var pagination: TCGCollectionCursor
    private let identity: (Row) -> ID
    private lazy var ids = Set(rows.map(identity))

    public init(rows: [Row], pagination: TCGCollectionCursor, identity: @escaping (Row) -> ID) {
        self.rows = rows
        self.pagination = pagination
        self.identity = identity
    }

    public init(rows: [Row], identity: @escaping (Row) -> ID) {
        self.init(rows: rows, pagination: .init(nextCursor: nil, visitedCursors: [], pageCount: 0), identity: identity)
    }

    public mutating func append(_ rows: [Row], nextCursor: String?) -> Bool {
        if let nextCursor {
            guard !nextCursor.isEmpty else { return false }
            guard pagination.visitedCursors.insert(nextCursor).inserted else { return false }
        }
        let unseenRows = rows.filter { ids.insert(identity($0)).inserted }
        self.rows.append(contentsOf: unseenRows)
        pagination.nextCursor = nextCursor
        pagination.pageCount += 1
        return true
    }

    public struct Loaded<Page> {
        public let firstPage: Page
        public let lastPage: Page
        public let pages: TCGCollectionListSession<Row, ID>
    }

    @MainActor
    public func read<Page, Failure: Error>(
        _ read: Read,
        rows: (Page) -> [Row],
        nextCursor: (Page) -> String?,
        invalidCursor: Failure,
        isCurrent: @MainActor () -> Bool,
        fetch: @MainActor (String?) async -> Result<Page, Failure>
    ) async -> Result<Loaded<Page>?, Failure> {
        let initial: Self
        let depth: Int
        switch read {
        case .refresh:
            initial = Self(rows: [], identity: identity)
            depth = max(1, pagination.pageCount)
        case .nextPage:
            initial = self
            depth = pagination.pageCount + 1
        }
        var firstPage: Page?
        var lastPage: Page?
        let result: Result<Self?, Failure> = await TCGCollectionListLoader.load(
            initial,
            through: depth,
            pagination: \.pagination
        ) { pages in
            guard !Task.isCancelled, isCurrent() else { return .success(nil) }
            let result = await fetch(pages.pagination.nextCursor)
            guard !Task.isCancelled, isCurrent() else { return .success(nil) }
            return result.flatMap { page in
                var updated = pages
                guard updated.append(rows(page), nextCursor: nextCursor(page)) else { return .failure(invalidCursor) }
                if firstPage == nil { firstPage = page }
                lastPage = page
                return .success(updated)
            }
        }
        return result.map { pages in
            guard let pages, let firstPage, let lastPage else { return nil }
            return .init(firstPage: firstPage, lastPage: lastPage, pages: pages)
        }
    }
}
