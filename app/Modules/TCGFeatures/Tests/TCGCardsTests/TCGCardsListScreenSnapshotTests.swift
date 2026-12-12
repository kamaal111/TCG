//
//  TCGCardsListScreenSnapshotTests.swift
//  TCGFeatures
//
//  Created by Kamaal M Farah on 7/20/26.
//

import Foundation
import SwiftUI
import TCGCardsCore
import TCGDesignSystem
import TCGDomain
import TCGModels
import TCGPreferences
import TCGSnapshotTesting
import TCGTestUtils
import TCGUtils
import Testing

@testable import TCGCards
@testable import TCGClient

@Suite("TCGCards List Screen Snapshot Tests", .tags(.snapshot))
@MainActor
struct TCGCardsListScreenSnapshotTests {
    @Test
    func `Renders colored tag chips beside the game with wrapping`() async throws {
        let card = try #require(PreviewTCGCardsClient.sampleCards.first)
        let tags: [CardTag] = [
            .init(id: CardsTestIDs.primary, name: "Japan trip", colorHex: "#FDE68A"),
            .init(id: CardsTestIDs.secondary, name: "For trade", colorHex: "#172554"),
            .init(id: CardsTestIDs.third, name: "Binder project", colorHex: "#BBF7D0"),
        ]
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: [card.replacingTags(tags)])),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: feature)
        #expect(feature.cards.first?.card.tags == tags)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Hides prices and purchase changes while preserving card counts`() async {
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = true
        let feature = TCGCards(
            client: .preview(
                cardsOutcome: .success(cards: [
                    purchaseCard(id: CardsTestIDs.primary, change: 25, purchases: nil)
                ])
            ),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: feature)
        #expect(feature.cards.first?.card.purchasePriceChangePercent == 25)
        #expect(feature.cards.first?.card.totalQuantity == 3)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(feature: feature, model: model).environment(\.tcgPricePrivacy, privacy)
        }
    }

    @Test
    func `Renders the purchase total when market pricing is missing`() async {
        let model = TCGCardsListScreenModel(preferences: nil)
        let feature = makePurchaseFallbackFeature()
        await model.load(using: feature)
        #expect(feature.cards.first?.price?.status == .noPrice)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Hides the purchase total when prices are hidden`() async {
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = true
        let feature = makePurchaseFallbackFeature()
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: feature)
        #expect(feature.cards.first?.price?.status == .noPrice)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(feature: feature, model: model).environment(\.tcgPricePrivacy, privacy)
        }
    }

    @Test
    func `Hides unavailable pricing status while preserving card counts`() async {
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = true
        let feature = makeUnavailableFeature(allUnavailable: true)
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: feature)
        #expect(feature.cards.allSatisfy { $0.price?.status == .unavailable })
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(feature: feature, model: model).environment(\.tcgPricePrivacy, privacy)
        }
    }

    @Test
    func `Renders selected illustrator filter`() async {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        model.filterState.game = .pokemon
        model.filterState.illustrators = ["Mitsuhiro Arita"]
        await model.load(using: feature)
        #expect(feature.cards.count == 1)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Renders purchase gains losses and stable cards`() async {
        let samples = [
            purchaseCard(id: CardsTestIDs.primary, change: 25, purchases: nil),
            purchaseCard(id: CardsTestIDs.secondary, change: -25, purchases: nil),
            purchaseCard(id: CardsTestIDs.third, change: 0, purchases: nil),
            purchaseCard(id: CardsTestIDs.fourth, change: nil, purchases: nil),
        ]
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: samples)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: feature)
        #expect(feature.cards.count == 4)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Renders the loading pagination footer`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGCollectionPaginationFooter(isLoading: true, errorDescription: nil, failureTitle: nil, retry: {})
        }
    }

    @Test
    func `Renders the pagination retry footer`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGCollectionPaginationFooter(
                isLoading: false,
                errorDescription: TCGCardsOperationError.serverUnavailable.errorDescription,
                failureTitle: nil,
                retry: {}
            )
        }
    }

    private func makePurchaseFallbackFeature() -> TCGCards {
        let purchases: [CardPurchase] = [
            .init(
                id: nil,
                condition: .nearMint,
                quantity: 2,
                purchasePrice: 4,
                currency: .eur,
                automaticPriceDate: nil,
                displayPrice: nil
            ),
            .init(
                id: nil,
                condition: .played,
                quantity: 1,
                purchasePrice: 6,
                currency: .eur,
                automaticPriceDate: nil,
                displayPrice: nil
            ),
        ]
        let card = purchaseCard(id: CardsTestIDs.primary, change: nil, purchases: purchases)
        let entry = CardWithPrice(
            card: card,
            price: .init(cardId: card.id, status: .noPrice, price: nil, valuation: nil),
            imageURL: nil,
            contentHash: nil,
            searchIdentifiers: nil
        )
        return TCGCards(
            client: .preview(cardsOutcome: .successWithPrices([entry])),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
    }

    private func purchaseCard(id: UUID, change: Double?, purchases: [CardPurchase]?) -> Card {
        let source = PreviewTCGCardsClient.sampleCards[0]
        return Card(
            id: id,
            game: source.game,
            name: source.name,
            setName: source.setName,
            cardNumber: source.cardNumber,
            notes: nil,
            createdAt: source.createdAt,
            updatedAt: source.updatedAt,
            purchases: purchases ?? source.purchases,
            purchasePriceChangePercent: change,
            displayCurrency: nil,
            collectionID: nil,
            allocationAdjustments: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            rarity: nil,
            tags: [],
            language: nil
        )
    }

    @Test
    func `Renders multiple selected sets`() async {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        model.filterState.setNames = ["Base Set", "Romance Dawn"]
        await model.load(using: feature)
        #expect(feature.cards.count == 2)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Renders no matching sets`() async {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        model.filterState.setNames = ["Crown Zenith"]
        await model.load(using: feature)
        #expect(feature.cards.isEmpty)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    #if os(iOS)
        @Test
        func `Renders selected sets with large text`() async {
            let feature = TCGCards(
                client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
                snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                now: { .now },
                logger: TCGLogging.logger(from: TCGCards.self)
            )
            let model = TCGCardsListScreenModel(preferences: nil)
            model.filterState.setNames = ["Base Set", "Romance Dawn"]
            await model.load(using: feature)
            #expect(feature.cards.count == 2)
            await assertScreenSnapshot(
                testName: #function,
                fileID: #fileID,
                file: #filePath,
                line: #line,
                column: #column
            ) {
                makeScreen(feature: feature, model: model).environment(\.dynamicTypeSize, .accessibility3)
            }
        }
    #endif

    @Test
    func `Renders a populated collection`() async throws {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: feature)
        #expect(feature.cards.count == 2)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Renders an empty collection`() async throws {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .empty),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: feature)
        #expect(feature.cards.isEmpty)
        #expect(model.toast == nil)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Renders a One Piece filter`() async {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        model.filterState.game = .onePiece
        await model.load(using: feature)
        #expect(feature.cards.map(\.card.game) == [.onePiece])
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    #if os(iOS)
        @Test
        func `Renders the game filter with large text`() async throws {
            let feature = TCGCards(
                client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
                snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                now: { .now },
                logger: TCGLogging.logger(from: TCGCards.self)
            )
            let model = TCGCardsListScreenModel(preferences: nil)
            await model.load(using: feature)
            #expect(feature.cards.count == 2)
            await assertScreenSnapshot(
                testName: #function,
                fileID: #fileID,
                file: #filePath,
                line: #line,
                column: #column
            ) {
                makeScreen(feature: feature, model: model)
                    .environment(\.dynamicTypeSize, .accessibility3)
            }
        }
    #endif

    @Test
    func `Renders a collection with some unavailable prices`() async throws {
        let feature = makeUnavailableFeature(allUnavailable: false)
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: feature)
        #expect(feature.cards.map(\.price?.status) == [.unavailable, .priced])
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Renders a collection with all prices unavailable`() async throws {
        let feature = makeUnavailableFeature(allUnavailable: true)
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: feature)
        #expect(feature.cards.allSatisfy { $0.price?.status == .unavailable })
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test func `Renders list editing controls with filters`() async {
        let feature = TCGCards(
            client: .preview(hasValidCredentials: false),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: feature)
        #expect(!feature.cards.isEmpty)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(feature: feature, model: model).environment(\.isEditingCollection, true)
        }
    }

    private func makeUnavailableFeature(allUnavailable: Bool) -> TCGCards {
        let cards = PreviewTCGCardsClient.sampleCards.enumerated()
            .map { index, card in
                CardWithPrice(
                    card: card,
                    price: allUnavailable || index == 0
                        ? OwnedCardPrice(cardId: card.id, status: .unavailable, price: nil, valuation: nil)
                        : PreviewTCGCardsClient.price(for: card),
                    imageURL: nil,
                    contentHash: nil,
                    searchIdentifiers: nil
                )
            }
        return TCGCards(
            client: .preview(cardsOutcome: .successWithPrices(cards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
    }

    private func makeScreen(feature: TCGCards, model: TCGCardsListScreenModel) -> some View {
        NavigationStack { TCGCardsListScreen(model: model, hidesScrollBackground: false) }
            .environment(feature)
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
    }
}
