import TCGUtils
import Testing

@testable import TCGCards
@testable import TCGClient

enum CollectionTestFixtures {
    static func collection(
        columns: Int,
        rows: Int,
        pages: [BinderPage]
    ) -> CardBinderCollection {
        CardBinderCollection(
            id: CardsTestIDs.primary,
            name: "Favorites",
            isUnfiled: false,
            columns: columns,
            rows: rows,
            revision: 0,
            pages: pages,
            kind: .regular,
            dependencyOnly: nil,
            wishlistPreviews: nil
        )
    }

    static let emptyPage = BinderPage(id: CardsTestIDs.secondary, slots: [])

    static func binder(columns: Int, rows: Int) -> CardBinderCollection {
        collection(columns: columns, rows: rows, pages: [emptyPage])
    }

    @MainActor
    static func loadedContext() async -> Context {
        let client = TCGClient.preview(hasValidCredentials: false)
        let cards = TCGCards(
            client: client,
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let collections = TCGCollections(
            client: client,
            defaults: nil,
            logger: TCGLogging.logger(from: TCGCollections.self)
        )
        await collections.reload(using: cards, force: true, loadsList: true)
        return Context(cards: cards, collections: collections)
    }

    @MainActor
    static func emptyBinderContext() async throws -> Context {
        let context = await loadedContext()
        #expect(
            await context.collections.createAndSelect(
                .init(name: "Favorites", kind: .regular, layout: nil),
                using: context.cards
            )
        )
        var collection = try #require(context.collections.selected)
        collection.pages = [emptyPage]
        #expect(await context.collections.save(collection, using: context.cards))
        return context
    }

    @MainActor
    static func selectedContext() async throws -> Context {
        let context = await loadedContext()
        let cards = context.cards.cards
        #expect(
            await context.collections.createAndSelect(
                .init(name: "Favorites", kind: .regular, layout: nil),
                using: context.cards
            )
        )
        let collection = try #require(context.collections.selected)
        for card in cards {
            var values = CardFormValues(card: card.card)
            values.collectionID = collection.id
            _ = try await context.cards.updateCard(id: card.card.id, values: values, includesTags: false).get()
        }
        return context
    }

    struct Context {
        let cards: TCGCards
        let collections: TCGCollections
    }
}
