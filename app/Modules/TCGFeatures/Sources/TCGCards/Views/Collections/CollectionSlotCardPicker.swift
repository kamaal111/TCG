import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGWishlist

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

    @Environment(\.dismiss) private var dismiss
    @Environment(\.tcgWishlist) private var wishlist
    @Environment(TCGCards.self) private var cards
    let source: Source
    let select: (Choice) async -> Void
    @State private var query = ""
    @State private var items: [Item] = []
    @State private var cursor: String?
    @State private var failure: String?
    @State private var loading = false
    @State private var isSelecting = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    Button {
                        isSelecting = true
                        Task { await select(item.choice) }
                    } label: {
                        HStack {
                            CardArtworkView(thumbnailURL: item.image)
                                .frame(width: Metrics.thumbnailSize.width, height: Metrics.thumbnailSize.height)
                            Text(verbatim: item.name)
                        }
                    }
                    .buttonStyle(.plain)
                }
                if loading { ProgressView() }
                if let failure { TCGInlineError(failure) }
                if cursor != nil && !loading {
                    Button {
                        Task { await load(reset: false) }
                    } label: {
                        Text("Load more", bundle: .module)
                    }
                }
                if items.isEmpty && !loading && failure == nil {
                    Text("No matching cards", bundle: .module)
                }
            }
            .disabled(isSelecting)
            .navigationTitle(source.title)
            .searchable(text: $query)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
            }
            .task(id: query) {
                if !query.isEmpty {
                    do { try await Task.sleep(for: ModuleConfig.searchDebounce) } catch { return }
                }
                await load(reset: true)
            }
        }
        .frame(minWidth: Metrics.minimumSheetSize.width, minHeight: Metrics.minimumSheetSize.height)
    }

    private func load(reset: Bool) async {
        let input = query
        if reset {
            items = []
            cursor = nil
        }
        failure = nil
        loading = true
        defer { if query == input { loading = false } }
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
                if query == input { failure = error.localizedDescription }
                return
            }
        case .wishlist:
            guard let wishlist else { return }
            switch await wishlist.page(.init(filters: filters, cursor: cursor)) {
            case .success(let page):
                result = (
                    page.entries.compactMap { card in
                        card.printingKey.map { Item(choice: .wishlist($0), name: card.name, image: card.imageURL) }
                    }, page.nextCursor
                )
            case .failure(let error):
                if query == input { failure = error.localizedDescription }
                return
            }
        }
        guard !Task.isCancelled, query == input else { return }
        let existing = Set(items.map(\.id))
        items += result.items.filter { !existing.contains($0.id) }
        cursor = result.nextCursor
    }
}
