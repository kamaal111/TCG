import SwiftUI
import TCGDesignSystem
import TCGPreferences
import TCGSnapshotTesting
import TCGTestUtils
import TCGUtils
import Testing

@testable import TCGCards
@testable import TCGClient

@Suite("Collection Detail Screen Snapshot Tests", .tags(.snapshot))
@MainActor
struct TCGCardDetailScreenSnapshotTests {
    @Test
    func `Hides purchase costs and market pricing while preserving quantities`() async {
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = true
        let source = PreviewTCGCardsClient.sampleCards[0]
        let card = Card(
            id: source.id,
            game: source.game,
            name: source.name,
            setName: source.setName,
            cardNumber: source.cardNumber,
            notes: nil,
            createdAt: source.createdAt,
            updatedAt: source.updatedAt,
            purchases: [
                .init(
                    id: nil,
                    condition: .nearMint,
                    quantity: 3,
                    purchasePrice: 5,
                    currency: .eur,
                    automaticPriceDate: nil,
                    displayPrice: nil
                )
            ],
            purchasePriceChangePercent: nil,
            displayCurrency: nil,
            collectionID: nil,
            allocationAdjustments: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            rarity: nil,
            tags: [],
            language: nil
        )
        let model = TCGCardDetailScreenModel(
            card: .init(
                card: card,
                price: PreviewTCGCardsClient.price(for: card),
                imageURL: nil,
                contentHash: nil,
                searchIdentifiers: nil
            )
        )
        #expect(model.card.card.purchases.first?.purchasePrice == 5)
        #expect(model.card.card.totalQuantity == 3)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: false,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
            .environment(\.tcgPricePrivacy, privacy)
            .environment(
                \.tcgPreferences,
                TCGPreferences(
                    client: .preview(hasValidCredentials: false),
                    defaults: nil,
                    logger: TCGLogging.logger(from: TCGPreferences.self)
                )
            )
        }
    }

    @Test
    func `Hides unavailable pricing in collection details`() async {
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = true
        let model = makeModel(status: .unavailable)
        #expect(model.card.price?.status == .unavailable)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: false,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
            .environment(\.tcgPricePrivacy, privacy)
        }
    }

    @Test
    func `Renders known illustrator while current pricing is unavailable`() async {
        let source = PreviewTCGCardsClient.sampleCards[1]
        let card = Card(
            id: source.id,
            game: .pokemon,
            name: source.name,
            setName: source.setName,
            cardNumber: source.cardNumber,
            notes: nil,
            createdAt: source.createdAt,
            updatedAt: source.updatedAt,
            purchases: [],
            purchasePriceChangePercent: nil,
            displayCurrency: nil,
            collectionID: nil,
            allocationAdjustments: nil,
            illustrator: "Mitsuhiro Arita",
            englishSearchAlias: nil,
            rarity: nil,
            tags: [],
            language: nil
        )
        let model = TCGCardDetailScreenModel(
            card: .init(
                card: card,
                price: .init(cardId: card.id, status: .unavailable, price: nil, valuation: nil),
                imageURL: nil,
                contentHash: nil,
                searchIdentifiers: nil
            )
        )
        #expect(model.card.card.illustrator == "Mitsuhiro Arita")
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: false,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test
    func `Renders the English name below illustrator`() async {
        let model = makeJapaneseCardModel(illustrator: "Mitsuhiro Arita")
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: false,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test
    func `Renders the English name when illustrator is unavailable`() async {
        let model = makeJapaneseCardModel(illustrator: nil)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: false,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test
    func `Renders purchase batch costs`() async {
        let source = PreviewTCGCardsClient.sampleCards[0]
        let card = Card(
            id: source.id,
            game: source.game,
            name: source.name,
            setName: source.setName,
            cardNumber: source.cardNumber,
            notes: nil,
            createdAt: source.createdAt,
            updatedAt: source.updatedAt,
            purchases: [
                .init(
                    id: UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 1, 1)),
                    condition: .nearMint,
                    quantity: 2,
                    purchasePrice: 2,
                    currency: .usd,
                    automaticPriceDate: nil,
                    displayPrice: nil
                ),
                .init(
                    id: UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 1, 2)),
                    condition: .played,
                    quantity: 1,
                    purchasePrice: nil,
                    currency: nil,
                    automaticPriceDate: nil,
                    displayPrice: nil
                ),
            ],
            purchasePriceChangePercent: nil,
            displayCurrency: nil,
            collectionID: nil,
            allocationAdjustments: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            rarity: nil,
            tags: [],
            language: nil
        )
        let model = TCGCardDetailScreenModel(
            card: .init(
                card: card,
                price: PreviewTCGCardsClient.price(for: card),
                imageURL: nil,
                contentHash: nil,
                searchIdentifiers: nil
            )
        )
        #expect(model.card.card.purchases.count == 2)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: false,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test
    func `Renders priced collection details`() async {
        let model = makeModel(status: .priced)
        #expect(model.editor == nil)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: false,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test
    func `Renders collection details without pricing`() async {
        let model = makeModel(status: .noPrice)
        #expect(model.card.price?.price == nil)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: false,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test
    func `Renders the card collection name after saving a move from All Cards`() async throws {
        let context = await CollectionTestFixtures.loadedContext()
        try #require(
            await context.collections.createAndSelect(
                .init(name: "Favorites", kind: .regular, layout: nil),
                using: context.cards
            )
        )
        let favorites = try #require(context.collections.selected)
        await context.collections.select(.allCards, using: context.cards, loadsList: true)
        let sourceID = PreviewTCGCardsClient.sampleCards[0].id
        let card = try #require(context.cards.cards.first { $0.card.id == sourceID })
        let model = TCGCardDetailScreenModel(card: card)
        model.edit()
        let editor = try #require(model.editor)
        editor.values.collectionID = favorites.id

        await model.save(using: context.cards)

        #expect(context.collections.destination == .allCards)
        #expect(model.editor == nil)
        #expect(model.card.card.collectionID == favorites.id)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(model, isEditingCollection: false, cards: context.cards)
                .environment(\.tcgCollections, context.collections)
        }
    }

    @Test
    func `Hides the collection row for an unfiled card`() async throws {
        let context = await CollectionTestFixtures.loadedContext()
        let sourceID = PreviewTCGCardsClient.sampleCards[0].id
        let card = try #require(context.cards.cards.first { $0.card.id == sourceID })
        let model = TCGCardDetailScreenModel(card: card)
        #expect(model.card.card.collectionID == nil)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(model, isEditingCollection: false, cards: context.cards)
                .environment(\.tcgCollections, context.collections)
        }
    }

    @Test
    func `Renders unavailable collection pricing`() async {
        let model = makeModel(status: .unavailable)
        #expect(model.card.price?.status == .unavailable)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: false,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test
    func `Renders editing with both save controls`() async {
        let model = makeModel(status: .priced)
        model.edit()
        #expect(model.editor != nil)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: true,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test
    func `Renders edit validation errors`() async throws {
        let model = makeModel(status: .priced)
        model.edit()
        let editor = try #require(model.editor)
        editor.values.batches = []
        await model.save(
            using: TCGCards(
                client: .preview(cardsOutcome: .empty),
                snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                now: { .now },
                logger: TCGLogging.logger(from: TCGCards.self)
            )
        )
        #expect(editor.fieldErrors[.quantities] != nil)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: true,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test func `Renders card editing access in collection edit mode`() async {
        let model = makeModel(status: .priced)
        #expect(model.editor == nil)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: true,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    #if os(iOS)
        @Test func `Renders direct card editing outside collection edit mode`() async {
            let model = makeModel(status: .priced)
            model.edit()
            #expect(model.editor != nil)
            await assertScreenSnapshot(
                testName: #function,
                fileID: #fileID,
                file: #filePath,
                line: #line,
                column: #column
            ) {
                makeScreen(
                    model,
                    isEditingCollection: false,
                    cards: TCGCards(
                        client: .preview(cardsOutcome: .empty),
                        snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                        now: { .now },
                        logger: TCGLogging.logger(from: TCGCards.self)
                    )
                )
            }
        }

        @Test func `Renders downloaded card details without editing controls`() async {
            let model = makeModel(status: .priced)
            let cards = TCGCards(
                client: .preview(cardsOutcome: .empty),
                snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                now: { .now },
                logger: TCGLogging.logger(from: TCGCards.self)
            )
            cards.useDownloadedCards([model.card])
            #expect(cards.isReadOnly)
            await assertScreenSnapshot(
                testName: #function,
                fileID: #fileID,
                file: #filePath,
                line: #line,
                column: #column
            ) {
                makeScreen(model, isEditingCollection: true, cards: cards)
            }
        }
    #endif

    @Test
    func `Renders owned condition prices and estimates`() async {
        let card = PreviewTCGCardsClient.sampleCards[1]
        #expect(card.quantities.contains { $0.condition == .mint })
        let pricedOn = Date(timeIntervalSince1970: 1_750_000_000)
        let quotes = card.quantities.map { quantity in
            ConditionValue(
                condition: quantity.condition,
                currency: .usd,
                amountText: "$22.22",
                basis: .adjusted,
                conversionUnavailable: nil
            )
        }
        let priced = PricedCard(
            id: "owned-conditions",
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: card.game,
            name: card.name,
            cardNumber: card.cardNumber,
            setName: nil,
            rarity: nil,
            illustrator: card.illustrator,
            englishSearchAlias: card.englishSearchAlias,
            variantName: nil,
            imageURL: nil,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: .init(
                preferredCurrency: .usd,
                headline: nil,
                headlineText: nil,
                market: nil,
                conditionPrices: nil,
                conditionValues: quotes,
                gradedPrices: nil,
                conversionUnavailable: false
            ),
            pricedOn: pricedOn,
            pricedOnText: "Jun 15, 2025",
            fetchedAtText: "Jun 15, 2025 at 3:06 PM",
            language: nil
        )
        let price = OwnedCardPrice(cardId: card.id, status: .priced, price: priced, valuation: nil)
        let model = TCGCardDetailScreenModel(
            card: .init(card: card, price: price, imageURL: nil, contentHash: nil, searchIdentifiers: nil)
        )

        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: false,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test
    func `Renders graded-only owned details`() async {
        let card = PreviewTCGCardsClient.sampleCards[0]
        let pricedOn = Date(timeIntervalSince1970: 1_750_000_000)
        let priced = PricedCard(
            id: "graded-only",
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: card.game,
            name: card.name,
            cardNumber: card.cardNumber,
            setName: nil,
            rarity: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            variantName: nil,
            imageURL: nil,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: .init(
                preferredCurrency: .usd,
                headline: nil,
                headlineText: nil,
                market: nil,
                conditionPrices: nil,
                conditionValues: [],
                gradedPrices: [
                    .init(
                        company: "PSA",
                        grade: 10,
                        currency: .usd,
                        lowText: "$80.00",
                        marketText: "$100.00",
                        population: nil
                    )
                ],
                conversionUnavailable: false
            ),
            pricedOn: pricedOn,
            pricedOnText: "Jun 15, 2025",
            fetchedAtText: "Jun 15, 2025 at 3:06 PM",
            language: nil
        )
        let price = OwnedCardPrice(cardId: card.id, status: .noPrice, price: priced, valuation: nil)
        let model = TCGCardDetailScreenModel(
            card: .init(card: card, price: price, imageURL: nil, contentHash: nil, searchIdentifiers: nil)
        )

        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                model,
                isEditingCollection: false,
                cards: TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    private func makeJapaneseCardModel(illustrator: String?) -> TCGCardDetailScreenModel {
        let source = PreviewTCGCardsClient.sampleCards[1]
        let card = Card(
            id: source.id,
            game: .pokemon,
            name: "ダーテング",
            setName: "Cyber Judge",
            cardNumber: "072/071",
            notes: nil,
            createdAt: source.createdAt,
            updatedAt: source.updatedAt,
            purchases: [],
            purchasePriceChangePercent: nil,
            displayCurrency: nil,
            collectionID: nil,
            allocationAdjustments: nil,
            illustrator: illustrator,
            englishSearchAlias: "Shiftry",
            rarity: nil,
            tags: [],
            language: nil
        )
        return TCGCardDetailScreenModel(
            card: .init(
                card: card,
                price: .init(cardId: card.id, status: .unavailable, price: nil, valuation: nil),
                imageURL: nil,
                contentHash: nil,
                searchIdentifiers: nil
            )
        )
    }

    private func makeModel(status: OwnedCardPriceStatus) -> TCGCardDetailScreenModel {
        let card = PreviewTCGCardsClient.sampleCards[0]
        let price =
            status == .priced
            ? PreviewTCGCardsClient.price(for: card)
            : OwnedCardPrice(cardId: card.id, status: status, price: nil, valuation: nil)
        return .init(card: .init(card: card, price: price, imageURL: nil, contentHash: nil, searchIdentifiers: nil))
    }

    private func makeScreen(
        _ model: TCGCardDetailScreenModel,
        isEditingCollection: Bool,
        cards: TCGCards
    ) -> some View {
        TCGCardDetailScreen(model: model)
            .environment(\.isEditingCollection, isEditingCollection)
            .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
            .environment(cards)
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
    }
}
