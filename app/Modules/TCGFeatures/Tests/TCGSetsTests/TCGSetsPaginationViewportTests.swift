import SwiftUI
import TCGDesignSystem
import TCGDomain
import TCGListSupport
import TCGSnapshotTesting
import TCGTestUtils
import TCGUtils
import Testing

@testable import TCGClient
@testable import TCGSets

@MainActor
@Suite(.serialized, .tags(.snapshotIOSOnly))
struct TCGSetsPaginationViewportTests {
    @Test(arguments: [false, true])
    func `Browsing sets keeps the viewport when the next page arrives`(sorted: Bool) async throws {
        let client = SetsViewportClient()
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = TCGSetsScreenModel(debounce: .zero)
        if sorted {
            model.options.sort = .init(field: CatalogSetListOptions.ownedCount, direction: .descending)
        }
        let request = model.request(game: .pokemon, collectionRevision: 0)
        let section = request.flatSection ?? .all
        await model.search(request, using: sets)
        try #require(model.page(for: section).entries.count == 36)

        let screen = TCGSetsScreen(
            gameSelection: TCGGameSelection(preferences: nil),
            path: .constant([]),
            isVisible: true,
            collectionRevision: 0,
            model: model,
            onWishlistMembershipChange: { _, _ in }
        ) { _, _ in EmptyView() }
        .tcgSets(sets)
        try await assertPaginationPreservesViewport(screen, gate: client.gate) {
            model.page(for: section).entries.count == 72
        }
    }

    @Test
    func `Browsing cards in a set keeps the viewport when the next page arrives`() async throws {
        let client = SetsViewportClient()
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = SetChecklistScreenModel(
            destination: .init(game: .pokemon, set: SetsViewportClient.summary(0).set),
            sets: sets,
            debounce: .zero
        )
        await model.search(model.request(collectionRevision: 0))
        try #require(model.page.entries.count == 36)

        let screen = NavigationStack {
            SetChecklistScreen(
                model: model,
                isVisible: true,
                collectionRevision: 0,
                onWishlistMembershipChange: { _, _ in }
            ) { _, _ in EmptyView() }
        }
        try await assertPaginationPreservesViewport(screen, gate: client.gate) { model.page.entries.count == 72 }
    }
}

private struct SetsViewportClient: TCGSetsClient {
    let gate = PaginationRequestGate()

    static func summary(_ index: Int) -> CatalogSetSummary {
        .init(
            set: .init(id: "set-\(index)", name: "Set \(index)"),
            logo: nil,
            symbol: nil,
            language: "en",
            releaseDate: nil,
            progress: .init(collected: 0, total: 72)
        )
    }

    func list(
        game: ClientCardGame,
        query: String?,
        section: CatalogSetListSection,
        options: ListOptions,
        cursor: String?
    ) async -> Result<CatalogSetPage<CatalogSetSummary>, CatalogSetsError> {
        if section == .inProgress { return .success(.init(entries: [], nextCursor: nil)) }
        let indices = await indices(for: cursor)
        return .success(.init(entries: indices.map(Self.summary), nextCursor: cursor == nil ? "next" : nil))
    }

    func checklist(
        game: ClientCardGame,
        setID: String,
        query: String?,
        filter: CatalogChecklistFilter,
        sort: CardListSort,
        rarity: CardFilterSelection,
        illustrators: CardFilterSelection,
        cursor: String?
    ) async -> Result<CatalogChecklistPage, CatalogSetsError> {
        let indices = await indices(for: cursor)
        let cards = indices.map { index in
            CatalogSetCard(
                number: String(index),
                printedNumber: String(index),
                name: "Card \(index)",
                imageURL: nil,
                owned: false,
                printing: nil
            )
        }
        return .success(
            .init(
                availableRarities: [],
                availableIllustrators: [],
                cards: .init(entries: cards, nextCursor: cursor == nil ? "next" : nil),
                set: Self.summary(0)
            )
        )
    }

    func detail(
        game: ClientCardGame,
        setID: String,
        number: String,
        printingKey: String?
    ) async -> Result<[PricedCard], CatalogSetsError> {
        .failure(.unavailable)
    }

    private func indices(for cursor: String?) async -> Range<Int> {
        guard cursor != nil else { return 0..<36 }
        await gate.suspend()
        return 36..<72
    }
}
