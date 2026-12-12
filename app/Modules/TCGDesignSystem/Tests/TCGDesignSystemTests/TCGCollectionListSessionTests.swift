import TCGListCore
import Testing

@testable import TCGDesignSystem

@MainActor
struct TCGCollectionListSessionTests {
    private typealias Session = TCGCollectionListSession<String, String>

    private struct Page {
        let rows: [String]
        let cursor: String?
    }

    private enum Failure: Error {
        case unavailable
    }

    @Test(arguments: [true, false])
    func `Refreshing a committed list replaces its loaded depth together`(succeeds: Bool) async throws {
        let session = Session(
            rows: ["old first", "old second"],
            pagination: .init(nextCursor: "old third", visitedCursors: ["old second", "old third"], pageCount: 2),
            identity: { $0 }
        )
        var requested: [String?] = []
        let result = await session.read(
            .refresh,
            rows: \.rows,
            nextCursor: \.cursor,
            invalidCursor: Failure.unavailable,
            isCurrent: { true },
            fetch: { cursor in
                requested.append(cursor)
                #expect(session.rows == ["old first", "old second"])
                #expect(session.pagination.nextCursor == "old third")
                if cursor == nil { return .success(Page(rows: ["new first"], cursor: "new second")) }
                return succeeds ? .success(Page(rows: ["new second"], cursor: nil)) : .failure(.unavailable)
            }
        )
        #expect(requested == [nil, "new second"])
        if succeeds {
            let replacement = try result.get()
            let loaded = try #require(replacement)
            #expect(loaded.pages.rows == ["new first", "new second"])
            #expect(loaded.pages.pagination.nextCursor == nil)
        } else {
            guard case .failure(.unavailable) = result else {
                Issue.record("Expected the failed refresh to return its error.")
                return
            }
            #expect(session.rows == ["old first", "old second"])
        }
    }
}
