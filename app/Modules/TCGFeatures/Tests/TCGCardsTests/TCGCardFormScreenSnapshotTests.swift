//
//  TCGCardFormScreenSnapshotTests.swift
//  TCGFeatures
//
//  Created by Kamaal M Farah on 7/20/26.
//

import SwiftUI
import TCGPreferences
import TCGSnapshotTesting
import TCGTestUtils
import TCGUtils
import Testing

@testable import TCGCards
@testable import TCGClient

@Suite("TCGCard Form Screen Snapshot Tests", .tags(.snapshot))
@MainActor
struct TCGCardFormScreenSnapshotTests {
    @Test
    func `Renders light and dark tag chips on an owned card form`() async {
        let model = TCGCardFormScreenModel(mode: .edit(PreviewTCGCardsClient.sampleCards[0]), initialValues: nil)
        model.values.batches = []
        model.values.tags = [
            .draft(.init(name: "Japan trip", colorHex: "#FDE68A")),
            .draft(.init(name: "Travel", colorHex: "#172554")),
        ]
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(model: model) }
    }

    @Test
    func `Keeps purchase inputs and totals visible when browsing prices are hidden`() async {
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = true
        let model = TCGCardFormScreenModel(mode: .edit(PreviewTCGCardsClient.sampleCards[0]), initialValues: nil)
        model.values.batches[0].priceText = "5.00"
        model.values.batches[0].quantity = 2
        model.values.batches[0].priceWasEdited = true
        #expect(model.values.batches[0].price == 5)
        #expect(model.values.batches[0].quantity == 2)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(model: model).environment(\.tcgPricePrivacy, privacy)
        }
    }

    @Test
    func `Renders multiple purchase batches`() async {
        let model = TCGCardFormScreenModel(
            mode: .add(PreviewTCGPricingClient.samplePricedCards[0]),
            initialValues: nil
        )
        model.values.batches = [
            .init(condition: .nearMint, quantity: 2, priceText: "", currency: .fallback),
            .init(condition: .nearMint, quantity: 3, priceText: "4", currency: .fallback),
        ]
        model.values.batches[1].priceWasEdited = true
        model.values.defaultMarketPrice = 300
        model.values.defaultMarketCurrency = .jpy
        model.values.marketPricedOn = .now
        model.configureCurrency(
            preferred: .jpy,
            rates: ExchangeRates(date: "2026-10-16", rates: ["USD": 1, "JPY": 150])
        )
        model.selectPurchaseCurrency(id: model.values.batches[0].id, currency: .usd)
        #expect(model.values.batches[0].priceText == "2")
        #expect(model.values.batches[0].currency == .usd)
        #expect(model.values.quantities == [.nearMint: 5])
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(model: model) }
    }

    @Test
    func `Renders a searched Pokemon add form`() async {
        let card = PreviewTCGPricingClient.samplePricedCards[1]
        #expect(card.game == .pokemon)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGCardFormScreen(pricedCard: card, onAdded: {})
                .environment(
                    TCGCards(
                        client: .preview(cardsOutcome: .empty),
                        snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                        now: { .now },
                        logger: TCGLogging.logger(from: TCGCards.self)
                    )
                )
        }
    }

    @Test
    func `Renders a searched One Piece add form`() async {
        let card = PreviewTCGPricingClient.samplePricedCards[0]
        #expect(card.game == .onePiece)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGCardFormScreen(pricedCard: card, onAdded: {})
                .environment(
                    TCGCards(
                        client: .preview(cardsOutcome: .empty),
                        snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                        now: { .now },
                        logger: TCGLogging.logger(from: TCGCards.self)
                    )
                )
        }
    }

    @Test
    func `Renders a prefilled edit form`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(model: .init(mode: .edit(PreviewTCGCardsClient.sampleCards[0]), initialValues: nil))
        }
    }

    @Test
    func `Renders an unfiled edit form before collections load`() async {
        let model = TCGCardFormScreenModel(mode: .edit(PreviewTCGCardsClient.sampleCards[0]), initialValues: nil)
        let collections = TCGCollections(
            client: .preview(hasValidCredentials: false),
            defaults: nil,
            logger: TCGLogging.logger(from: TCGCollections.self)
        )
        #expect(model.values.collectionID == nil)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(model: model).environment(\.tcgCollections, collections)
        }
        #expect(model.values.collectionID == nil)
        #expect(!model.hasUnsavedChanges)
    }

    @Test
    func `Renders validation errors`() async {
        let model = TCGCardFormScreenModel(mode: .add(CardsTestIDs.addPrinting), initialValues: nil)
        _ = await model.submit(
            using: TCGCards(
                client: .preview(cardsOutcome: .empty),
                snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                now: { .now },
                logger: TCGLogging.logger(from: TCGCards.self)
            )
        )
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(model: model) }
    }

    private func makeScreen(model: TCGCardFormScreenModel) -> some View {
        TCGCardFormScreen(model: model)
            .environment(
                TCGCards(
                    client: .preview(cardsOutcome: .empty),
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
    }
}
