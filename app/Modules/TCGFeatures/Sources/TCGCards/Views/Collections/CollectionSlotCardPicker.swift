import SwiftUI
import TCGCardDetails
import TCGClient
import TCGDesignSystem
import TCGListCore
import TCGWishlistCore

struct CollectionSlotCardPicker: View {
    private enum Metrics {
        static let thumbnailSize = CGSize(width: 32, height: 45)
        static let minimumSheetSize = CGSize(width: 320, height: 360)
    }

    enum Source: Hashable, Identifiable {
        case owned
        case wishlist

        var id: Self { self }

        var title: Text {
            switch self {
            case .owned: Text("Choose owned card", bundle: .module)
            case .wishlist: Text("Add from Wishlist", bundle: .module)
            }
        }
    }

    enum Choice: Hashable {
        case owned(UUID)
        case wishlist(String)
    }

    private struct Item: Identifiable {
        let choice: Choice
        let name: String
        let image: URL?
        var id: Choice { choice }
    }

    @Environment(\.tcgWishlist) private var wishlist
    @Environment(TCGCards.self) private var cards
    let source: Source
    let select: (Choice) async -> Void
    @State private var query = ""
    @State private var pages = TCGCollectionListSession<Item, Choice>(rows: [], identity: \.id)
    @State private var request = ListRequest()
    @State private var completedQuery: String?
    @State private var failure: String?
    @State private var isSelecting = false

    private var nextPage: TCGScrollPageID<String>? {
        guard completedQuery == query, !request.isLoading, failure == nil, !isSelecting,
            let cursor = pages.pagination.nextCursor
        else { return nil }
        return .init(scope: query, cursor: cursor)
    }

    private var data: TCGCollectionListData<Item, TCGScrollPageID<String>> {
        .init(
            session: pages,
            pagination: .init(
                status: .init(
                    hasContinuation: pages.pagination.nextCursor != nil,
                    isLoading: request.isLoading && !pages.rows.isEmpty,
                    errorDescription: failure,
                    failureTitle: failure != nil && pages.rows.isEmpty
                        ? Text("Couldn’t load cards", bundle: .module) : nil
                ),
                nextPage: { nextPage },
                load: { page in
                    guard page == nextPage else { return }
                    await load(reset: false)
                },
                retry: { await load(reset: completedQuery != query) }
            )
        )
    }

    var body: some View {
        TCGCollectionList(
            title: nil,
            search: .init(query: $query, prompt: Text("Search cards", bundle: .module), overlayAboveField: EmptyView()),
            usesGridLayout: false,
            hidesScrollBackground: false,
            onRefresh: nil,
            data: data
        ) {
            EmptyView()
        } content: { items in
            TCGCollectionRows(
                items: items,
                loadingTitle: request.isLoading && items.isEmpty ? Text("Loading cards…", bundle: .module) : nil,
                emptyContent: completedQuery == query && failure == nil && pages.pagination.nextCursor == nil
                    ? TCGCollectionNoMatches() : nil
            ) { item in
                Button {
                    isSelecting = true
                    Task {
                        await select(item.choice)
                        isSelecting = false
                    }
                } label: {
                    HStack {
                        CardArtworkView(thumbnailURL: item.image)
                            .frame(width: Metrics.thumbnailSize.width, height: Metrics.thumbnailSize.height)
                        Text(verbatim: item.name)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .disabled(isSelecting)
        .tcgSheet(source.title, closeLabel: Text("Cancel", bundle: .module), closeDisabled: isSelecting, onClose: nil)
        .interactiveDismissDisabled(isSelecting)
        .task(id: query) { await load(reset: true) }
        .frame(minWidth: Metrics.minimumSheetSize.width, minHeight: Metrics.minimumSheetSize.height)
    }

    private func load(reset: Bool) async {
        let input = query
        if !reset && (request.isLoading || completedQuery != input) { return }
        let id = request.begin()
        defer { request.finish(id) }
        failure = nil
        if reset {
            pages = .init(rows: [], identity: \.id)
            completedQuery = nil
            if !input.isEmpty {
                do { try await Task.sleep(for: ModuleConfig.searchDebounce) } catch { return }
            }
        }
        guard request.isCurrent(id), !Task.isCancelled, query == input else { return }
        let cursor = pages.pagination.nextCursor
        let filters = CardListFilters(
            game: nil,
            setNames: [],
            illustrators: [],
            query: input,
            rarity: nil,
            sort: nil,
            tagID: nil,
            languages: []
        )
        let result: (items: [Item], nextCursor: String?)
        switch source {
        case .owned:
            switch await cards.cardPage(
                .init(filters: filters, cursor: cursor, collectionID: nil, includesFilterOptions: false)
            ) {
            case .success(let page):
                result = (
                    page.cards.map { Item(choice: .owned($0.card.id), name: $0.card.name, image: $0.imageURL) },
                    page.nextCursor
                )
            case .failure(let error):
                if request.isCurrent(id), !Task.isCancelled, query == input { failure = error.localizedDescription }
                return
            }
        case .wishlist:
            guard let wishlist else {
                failure = WishlistError.unavailable.localizedDescription
                return
            }
            switch await wishlist.page(.init(filters: filters, cursor: cursor)) {
            case .success(let page):
                result = (
                    page.entries.compactMap { card in
                        card.printingKey.map { Item(choice: .wishlist($0), name: card.name, image: card.imageURL) }
                    }, page.nextCursor
                )
            case .failure(let error):
                if request.isCurrent(id), !Task.isCancelled, query == input { failure = error.localizedDescription }
                return
            }
        }
        guard request.isCurrent(id), !Task.isCancelled, query == input else { return }
        guard pages.append(result.items, nextCursor: result.nextCursor) else {
            failure = String(localized: "Couldn’t load cards", bundle: .module)
            return
        }
        completedQuery = input
    }
}
