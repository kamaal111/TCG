import SwiftUI
import TCGScrollTesting
import TCGTestUtils
import Testing

@testable import TCGDesignSystem

@MainActor
@Suite(.serialized, .tags(.snapshotIOSOnly))
struct TCGCollectionPaginationScrollTests {
    enum Layout: CaseIterable {
        case grid, rows, section
    }

    private static let viewport = CGRect(x: 0, y: 0, width: 380, height: 360)

    @Test(arguments: Layout.allCases)
    func `The following cursor waits until its marker is visible`(layout: Layout) async throws {
        let fixture = Fixture(layout: layout, initialCount: 40)
        let host = PaginationScrollHost(Screen(fixture: fixture), viewport: Self.viewport)
        defer { host.close() }

        try await scrollToFirstPageEnd(in: host)
        let initial = host.metrics

        fixture.page = "page-2"
        try await waitUntil("Request page 2") { fixture.requested == ["page-2"] }
        try await waitUntil("Lay out the page 2 spinner") { host.metrics.height > initial.height }
        fixture.finish(appending: 40, nextPage: "page-3")
        try await waitUntil("Lay out page 2") { host.metrics.height > initial.height + 600 }
        try #require(fixture.requested == ["page-2"])

        let beforeLastPage = host.metrics
        try await waitUntil("Reach the new marker and request page 3") {
            if fixture.requested == ["page-2", "page-3"] { return true }
            host.scrollToBottom()
            return false
        }
        try await waitUntil("Lay out the page 3 spinner") {
            let current = host.metrics
            return current.offset > beforeLastPage.offset + 200 && current.height > beforeLastPage.height
        }
        fixture.finish(appending: 40, nextPage: nil)
        try await waitUntil("Lay out the final page") { host.metrics.height > beforeLastPage.height + 600 }
        #expect(fixture.requested == ["page-2", "page-3"])
    }

    @Test
    func `A new cursor loads when the marker stays visible after a short page`() async throws {
        let fixture = Fixture(layout: .grid, initialCount: 2)
        let host = PaginationScrollHost(Screen(fixture: fixture), viewport: Self.viewport)
        defer { host.close() }

        fixture.page = "page-2"
        try await waitUntil("Request page 2") { fixture.requested == ["page-2"] }
        fixture.finish(appending: 2, nextPage: "page-3")
        try await waitUntil("Request page 3 while the marker is still visible") {
            fixture.requested == ["page-2", "page-3"]
        }
    }

    @Test
    func `A failed page leaves the viewport in place and waits for retry`() async throws {
        let fixture = Fixture(layout: .section, initialCount: 40)
        let host = PaginationScrollHost(Screen(fixture: fixture), viewport: Self.viewport)
        defer { host.close() }

        try await scrollToFirstPageEnd(in: host)
        let initial = host.metrics
        fixture.page = "page-2"
        try await waitUntil("Request page 2") { fixture.requested == ["page-2"] }
        try await waitUntil("Lay out the page 2 spinner") { host.metrics.height > initial.height }

        let loadingHeight = host.metrics.height
        fixture.fail()
        try await waitUntil("Lay out the retry controls") { host.metrics.height > loadingHeight }
        #expect(abs(host.metrics.offset - initial.offset) < 8)
        #expect(fixture.requested == ["page-2"])
    }

    private func scrollToFirstPageEnd(in host: PaginationScrollHost<Screen>) async throws {
        try await waitUntil("Reach the bottom of the first page") {
            let current = host.metrics
            if current.offset > 200 && current.offset >= current.maxOffset - 1 { return true }
            if current.height > 600 { host.scrollToBottom() }
            return false
        }
    }

    private func waitUntil(_ milestone: String, _ condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        while clock.now < deadline {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition(), "\(milestone)")
    }

    @MainActor
    @Observable
    fileprivate final class Fixture {
        let layout: Layout
        var page: String?
        var requested: [String] = []
        private var session: TCGCollectionListSession<Int, Int>
        private var isLoading = false
        private var hasFailed = false
        private var hasContinuation = true

        init(layout: Layout, initialCount: Int) {
            self.layout = layout
            session = .init(rows: Array(0..<initialCount), identity: { $0 })
        }

        var data: TCGCollectionListData<Int, String> {
            .init(
                session: session,
                pagination: .init(
                    status: .init(
                        hasContinuation: hasContinuation,
                        isLoading: isLoading,
                        errorDescription: hasFailed ? "The next page is unavailable. Try again to continue." : nil,
                        failureTitle: hasFailed ? Text(verbatim: "Page unavailable") : nil
                    ),
                    nextPage: { self.page },
                    load: { page in
                        self.requested.append(page)
                        self.isLoading = true
                        self.page = nil
                    },
                    retry: {}
                )
            )
        }

        func finish(appending count: Int, nextPage: String?) {
            let start = session.rows.count
            _ = session.append(Array(start..<(start + count)), nextCursor: nextPage)
            hasContinuation = nextPage != nil
            page = nextPage
            isLoading = false
        }

        func fail() {
            isLoading = false
            hasFailed = true
        }
    }

    private struct Screen: View {
        let fixture: Fixture

        var body: some View {
            Group {
                switch fixture.layout {
                case .section:
                    TCGCollectionList(
                        title: nil,
                        search: Optional<TCGCollectionSearch<EmptyView>>.none,
                        usesGridLayout: false,
                        hidesScrollBackground: false,
                        onRefresh: nil
                    ) {
                        EmptyView()
                    } content: {
                        TCGCollectionListSection(data: fixture.data) { items in
                            rows(items)
                        } header: {
                            Text(verbatim: "Section")
                        }
                    }
                case .rows:
                    TCGCollectionList(
                        title: nil,
                        usesGridLayout: false,
                        hidesScrollBackground: false,
                        onRefresh: nil,
                        data: fixture.data
                    ) { items in
                        rows(items)
                    }
                case .grid:
                    TCGCollectionList(
                        title: nil,
                        usesGridLayout: true,
                        hidesScrollBackground: false,
                        onRefresh: nil,
                        data: fixture.data
                    ) { items in
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 0) {
                            ForEach(items, id: \.self) { item in
                                Text(item.formatted()).frame(height: 44)
                            }
                        }
                    }
                }
            }
            .frame(width: viewport.width, height: viewport.height)
        }

        private func rows(_ items: [Int]) -> some View {
            TCGCollectionRows(items: items, id: \.self, onDelete: nil) { item in
                Text(item.formatted()).frame(height: 44)
            }
        }
    }

}
