import Foundation
import TCGModels
import TCGUtils
import Testing

@testable import TCGCards
@testable import TCGClient

@Suite("TCGCards List Screen Model Tests")
@MainActor
struct TCGCardsListScreenModelTests {
    @Test
    func `Downloaded cards can change and clear alphabetical order`() async {
        let feature = TCGCards(
            client: .preview(hasValidCredentials: true),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        let source = PreviewTCGCardsClient.sampleCards.map {
            CardWithPrice(card: $0, price: nil, imageURL: nil, contentHash: nil, searchIdentifiers: nil)
        }
        feature.useDownloadedCards(source)
        model.filterState.options.sort = .init(field: "name", direction: .ascending)
        await model.load(using: feature)
        let names = source.map(\.card.name).sorted()
        #expect(feature.cards.map(\.card.name) == names)
        model.filterState.options.sort = .init(field: "name", direction: .descending)
        await model.load(using: feature)
        #expect(feature.cards.map(\.card.name) == Array(names.reversed()))
        model.filterState.options.sort = nil
        await model.load(using: feature)
        #expect(feature.cards.map(\.card.id) == source.map(\.card.id))
    }

    @Test
    func `Edit opens the saved card directly in the form`() {
        let model = TCGCardsListScreenModel(preferences: nil)
        let card = PreviewTCGCardsClient.sampleCards[1]
        let priced = CardWithPrice(
            card: card,
            price: PreviewTCGCardsClient.price(for: card),
            imageURL: nil,
            contentHash: nil,
            searchIdentifiers: nil
        )

        model.showEdit(for: priced)

        #expect(model.presentedForm?.id == .edit(card.id))
        let editor = TCGCardFormScreenModel(editing: priced)
        #expect(editor.values == CardFormValues(card: card))
    }

    @Test
    func `Adding then moving Pikachu preserves its purchases and excludes the current collection`() async throws {
        let context = await CollectionTestFixtures.loadedContext()
        let model = TCGCardsListScreenModel(preferences: nil)
        let pikachu = try #require(context.cards.cards.first { $0.card.name == "Pikachu" }).card
        let favorites = try await context.collections.create(.init(name: "Favorites", kind: .regular, layout: nil))
            .get()
        let trades = try await context.collections.create(.init(name: "Trades", kind: .regular, layout: nil)).get()
        #expect(pikachu.collectionID == nil)
        #expect(
            model.destinations(for: pikachu, in: context.collections.collections).map(\.id).contains(favorites.id)
        )

        await model.move(pikachu, to: favorites.summary, using: context.cards)

        let filed = try #require(context.cards.cards.first { $0.card.id == pikachu.id }).card
        #expect(filed.collectionID == favorites.id)
        let candidates = model.destinations(for: filed, in: context.collections.collections)
        #expect(candidates.contains { $0.id == trades.id })
        #expect(!candidates.contains { $0.isUnfiled || $0.id == favorites.id })
        await context.collections.select(.named(favorites.id), using: context.cards, loadsList: true)

        await model.move(filed, to: trades.summary, using: context.cards)

        #expect(!context.cards.cards.contains { $0.card.id == pikachu.id })
        await context.collections.select(.named(trades.id), using: context.cards, loadsList: true)
        let moved = try #require(context.cards.cards.first { $0.card.id == pikachu.id }).card
        #expect(moved.collectionID == trades.id)
        #expect(moved.purchases == pikachu.purchases)
        #expect(model.toast == nil)
    }

    @Test
    func `A failed move surfaces an error without changing the displayed membership`() async throws {
        let card = PreviewTCGCardsClient.sampleCards[1]
        let client = TCGClient.preview(
            cardsOutcome: .validationErrors([
                .init(code: "binder_full", path: ["collection_id"], message: "The binder is full.")
            ])
        )
        let cards = TCGCards(
            client: client,
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        let destination = CollectionTestFixtures.collection(columns: 3, rows: 3, pages: []).summary
        await model.load(using: cards)
        let before = try #require(cards.cards.first { $0.card.id == card.id }).card

        await model.move(before, to: destination, using: cards)

        #expect(cards.cards.first { $0.card.id == card.id }?.card == before)
        #expect(model.toast?.message.contains("binder is full") == true)
    }

    @Test
    func `Restores illustrator filters and clears them when switching game`() async throws {
        let suiteName = "TCGCardsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        let model = TCGCardsListScreenModel(preferences: preferences)
        model.filterState.game = .pokemon
        model.filterState.illustrators = ["Mitsuhiro Arita"]
        let restored = TCGCardsListScreenModel(preferences: preferences)
        #expect(restored.filterState.illustrators == ["Mitsuhiro Arita"])
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        await restored.load(using: feature)
        #expect(feature.cards.count == 1)
        #expect(feature.availableIllustrators == ["Mitsuhiro Arita"])
        restored.filterState.game = .onePiece
        #expect(restored.filterState.illustrators.isEmpty)
    }

    @Test
    func `Failed collection loads preserve saved selections`() async throws {
        let suiteName = "TCGCardsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        let model = TCGCardsListScreenModel(preferences: preferences)
        model.filterState.game = .pokemon
        model.filterState.setNames = ["Base Set"]
        let feature = TCGCards(
            client: .preview(cardsOutcome: .serverUnavailable),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )

        await model.load(using: feature)

        #expect(model.toast != nil)
        let restored = TCGCardsListScreenModel(preferences: preferences)
        #expect(restored.filterState.game == .pokemon)
        #expect(restored.filterState.setNames == ["Base Set"])
        model.dismissToast()
    }

    @Test
    func `Restores game and sets before the first collection load`() async throws {
        let suiteName = "TCGCardsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        let model = TCGCardsListScreenModel(preferences: preferences)
        model.filterState.game = .pokemon
        model.filterState.setNames = ["Base Set"]

        let restored = TCGCardsListScreenModel(preferences: preferences)
        #expect(restored.filterState.game == .pokemon)
        #expect(restored.filterState.setNames == ["Base Set"])
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        await restored.resumeLoadIfNeeded(using: feature)
        #expect(feature.cards.map(\.card.id) == [CardsTestIDs.secondary])
    }

    @Test
    func `Restores multiple sets under all games and saves sorted names`() throws {
        let suiteName = "TCGCardsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        let model = TCGCardsListScreenModel(preferences: preferences)
        model.filterState.setNames = ["Romance Dawn", "Base Set"]

        let restored = TCGCardsListScreenModel(preferences: preferences)
        #expect(restored.filterState.game == nil)
        #expect(restored.filterState.setNames == ["Base Set", "Romance Dawn"])
        #expect(preferences.stringArray(forKey: "TCGCards.filters.setNames") == ["Base Set", "Romance Dawn"])
    }

    @Test
    func `Changing games persists cleared sets while the same game preserves them`() throws {
        let suiteName = "TCGCardsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        let model = TCGCardsListScreenModel(preferences: preferences)
        model.filterState.game = .pokemon
        model.filterState.setNames = ["Base Set"]
        model.filterState.game = .pokemon
        #expect(TCGCardsListScreenModel(preferences: preferences).filterState.setNames == ["Base Set"])

        model.filterState.game = .onePiece
        let restored = TCGCardsListScreenModel(preferences: preferences)
        #expect(restored.filterState.game == .onePiece)
        #expect(restored.filterState.setNames.isEmpty)

        model.filterState.setNames = ["Romance Dawn"]
        model.filterState.game = nil
        #expect(preferences.object(forKey: "TCGCards.filters.game") == nil)
        let allGames = TCGCardsListScreenModel(preferences: preferences)
        #expect(allGames.filterState.game == nil)
        #expect(allGames.filterState.setNames.isEmpty)
    }

    @Test
    func `Clearing sets preserves the saved game`() throws {
        let suiteName = "TCGCardsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        let model = TCGCardsListScreenModel(preferences: preferences)
        model.filterState.game = .pokemon
        model.filterState.setNames = ["Base Set"]
        model.filterState.setNames = []

        let restored = TCGCardsListScreenModel(preferences: preferences)
        #expect(restored.filterState.game == .pokemon)
        #expect(restored.filterState.setNames.isEmpty)
    }

    @Test
    func `Missing preferences use all games and all sets`() throws {
        let suiteName = "TCGCardsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        let model = TCGCardsListScreenModel(preferences: preferences)

        #expect(model.filterState.game == nil)
        #expect(model.filterState.setNames.isEmpty)
        #expect(preferences.object(forKey: "TCGCards.filters.setNames") == nil)
    }

    @Test(arguments: ["invalid", "42"])
    func `Invalid stored games reset both filters`(game: String) throws {
        let suiteName = "TCGCardsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        preferences.set(game, forKey: "TCGCards.filters.game")
        preferences.set(["Base Set"], forKey: "TCGCards.filters.setNames")
        let model = TCGCardsListScreenModel(preferences: preferences)

        #expect(model.filterState.game == nil)
        #expect(model.filterState.setNames.isEmpty)
    }

    @Test
    func `Malformed stored preferences fall back without losing a valid game`() throws {
        let suiteName = "TCGCardsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        preferences.set("pokemon", forKey: "TCGCards.filters.game")
        preferences.set(["Base Set", 42], forKey: "TCGCards.filters.setNames")
        let model = TCGCardsListScreenModel(preferences: preferences)
        #expect(model.filterState.game == .pokemon)
        #expect(model.filterState.setNames.isEmpty)

        preferences.set(42, forKey: "TCGCards.filters.game")
        preferences.set(["Base Set"], forKey: "TCGCards.filters.setNames")
        let malformedGame = TCGCardsListScreenModel(preferences: preferences)
        #expect(malformedGame.filterState.game == nil)
        #expect(malformedGame.filterState.setNames.isEmpty)
    }

    @Test
    func `Restored unavailable sets remain selectable after loading`() async throws {
        let suiteName = "TCGCardsTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        let model = TCGCardsListScreenModel(preferences: preferences)
        model.filterState.game = .pokemon
        model.filterState.setNames = ["Crown Zenith"]
        let restored = TCGCardsListScreenModel(preferences: preferences)
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )

        await restored.resumeLoadIfNeeded(using: feature)

        #expect(feature.cards.isEmpty)
        #expect(restored.filterState.setNames == ["Crown Zenith"])
        #expect(restored.filterState.setChoices(feature.availableSetNames) == ["Base Set", "Crown Zenith"])
        #expect(TCGCardsListScreenModel(preferences: preferences).filterState.setNames == ["Crown Zenith"])
    }

    @Test
    func `Combines game and set selections without narrowing the choices`() async {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        model.filterState.setNames = ["Base Set"]
        await model.load(using: feature)
        #expect(feature.cards.map(\.card.id) == [CardsTestIDs.secondary])
        #expect(model.filterState.setChoices(feature.availableSetNames) == ["Base Set", "Romance Dawn"])

        model.filterState.setNames.insert("Romance Dawn")
        await model.load(using: feature)
        #expect(feature.cards.map(\.card) == PreviewTCGCardsClient.sampleCards)

        model.filterState.game = .pokemon
        #expect(model.filterState.setNames.isEmpty)
        model.filterState.setNames = ["Romance Dawn"]
        await model.load(using: feature)
        #expect(feature.cards.isEmpty)
        #expect(model.filterState.setChoices(feature.availableSetNames) == ["Base Set", "Romance Dawn"])

        model.filterState.setNames = []
        await model.load(using: feature)
        #expect(feature.cards.map(\.card.id) == [CardsTestIDs.secondary])
    }

    @Test
    func `Filtered deletion removes the displayed card and retains its selection`() async throws {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        model.filterState.setNames = ["Base Set"]
        await model.load(using: feature)

        await model.delete(at: IndexSet(integer: 0), using: feature)

        #expect(feature.cards.isEmpty)
        #expect(feature.availableSetNames == ["Romance Dawn"])
        #expect(model.filterState.setNames == ["Base Set"])
        #expect(model.filterState.setChoices(feature.availableSetNames) == ["Base Set", "Romance Dawn"])
        model.filterState.setNames = []
        await model.load(using: feature)
        #expect(feature.cards.map(\.card.id) == [CardsTestIDs.primary])
    }

    @Test
    func `Multiple deletion offsets are captured before reloading the collection`() async {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: feature)

        await model.delete(at: IndexSet([0, 1]), using: feature)

        #expect(feature.cards.isEmpty)
        #expect(feature.availableSetNames.isEmpty)
    }

    @Test
    func `Adding outside the selected set refreshes choices without showing the new card`() async throws {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        model.filterState.game = .pokemon
        model.filterState.setNames = ["Base Set"]
        await model.load(using: feature)
        let id = try #require(UUID(uuidString: PreviewTCGPricingClient.samplePricedCards[1].id))
        let payload = CreateCardPayload(
            printing: .pricedCard(id),
            ownership: validValues.payload(includesTags: false),
            automaticPlacement: nil
        )
        try await feature.addCard(payload).get()

        #expect(feature.cards.map(\.card.id) == [CardsTestIDs.secondary])
        #expect(feature.availableSetNames == ["Base Set", "Crown Zenith"])
    }

    @Test
    func `Loads all games by default`() async {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)

        await model.load(using: feature)

        #expect(model.filterState.game == nil)
        #expect(feature.cards.map(\.card) == PreviewTCGCardsClient.sampleCards)
    }

    @Test
    func `Switches games and restores the complete collection`() async {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)

        model.filterState.game = .pokemon
        await model.load(using: feature)
        #expect(feature.cards.map(\.card.game) == [.pokemon])

        model.filterState.game = .onePiece
        await model.load(using: feature)
        #expect(feature.cards.map(\.card.game) == [.onePiece])

        model.filterState.game = nil
        await model.load(using: feature)
        #expect(feature.cards.map(\.card) == PreviewTCGCardsClient.sampleCards)
    }
}
