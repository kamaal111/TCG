//
//  PreviewTCGCardsClientTests.swift
//  TCGClient
//
//  Created by Kamaal M Farah on 7/20/26.
//

import Foundation
import TCGDomain
import Testing

@testable import TCGClient

@Suite("Preview TCGCards Client Tests")
struct PreviewTCGCardsClientTests {
    @Test
    func `Preview CSV import preserves a card’s existing tags`() async throws {
        let client = TCGClient.preview(cardsOutcome: .empty)
        let draft = NewCardTag(name: "Japan trip", colorHex: "#FDE68A")
        let ownership = UpdateCardPayload(
            notes: nil,
            purchases: previewPayload.purchases,
            collectionID: nil,
            tags: [.new(draft)]
        )
        let printingID = previewCreatePayload.pricedCardID
        let payload = CreateCardPayload(pricedCardID: printingID, ownership: ownership, automaticPlacement: nil)
        let card = try await client.cards.create(with: payload).get().card
        let tag = try #require(card.tags.first)
        let imported = try await client.cards.importCards(.init(cards: [.init(card: card, pricedCardID: printingID)]))
            .get()
        let stored = try await client.cards.details(id: card.id).get()

        #expect(imported.importedCount == 0)
        #expect(stored.card.tags == [tag])
    }

    @Test
    func `Preview sorts by the last update with stable ties in both directions`() async throws {
        let earlier = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3))
        let firstTie = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
        let secondTie = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2))
        let oldDate = Date(timeIntervalSince1970: 1)
        let newDate = Date(timeIntervalSince1970: 2)
        let client = TCGClient.preview(
            cardsOutcome: .success(cards: [
                ClientCardFixtures.card(id: earlier, setName: nil, createdAt: oldDate, updatedAt: oldDate),
                ClientCardFixtures.card(id: secondTie, setName: nil, createdAt: oldDate, updatedAt: newDate),
                ClientCardFixtures.card(id: firstTie, setName: nil, createdAt: oldDate, updatedAt: newDate),
            ])
        )

        let ascending = try await listCards(client, game: nil, sort: .updatedAtAscending).get()
        let descending = try await listCards(client, game: nil, sort: .updatedAtDescending).get()

        #expect(ascending.cards.map(\.card.id) == [earlier, firstTie, secondTie])
        #expect(descending.cards.map(\.card.id) == [firstTie, secondTie, earlier])
    }

    @Test
    func `Preview pages preserve complete set choices`() async throws {
        let source = PreviewTCGCardsClient.sampleCards[0]
        let cards = (0..<51).map { index in
            ClientCardFixtures.card(
                id: UUID(),
                setName: index == 50 ? "Other Set" : source.setName,
                createdAt: nil,
                updatedAt: nil
            )
        }
        let client = TCGClient.preview(cardsOutcome: .success(cards: cards))
        let first = try await listCards(client, game: nil, sort: nil).get()
        let second = try await client.cards.listPage(
            .init(
                filters: .init(
                    game: nil,
                    setNames: [],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil,
                    languages: []
                ),
                cursor: first.nextCursor,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()
        #expect(first.cards.count == 50)
        #expect(first.nextCursor == "50")
        #expect(second.cards.map(\.card.id) == [cards[50].id])
        #expect(second.nextCursor == nil)
        #expect(first.availableSetNames == [source.setName, "Other Set"])
        #expect(second.availableSetNames == first.availableSetNames)
    }

    @Test
    func `Set choices remain complete when filtering multiple sets across games`() async throws {
        let client = TCGClient.preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards))
        let selected = try await client.cards.listPage(
            .init(
                filters: .init(
                    game: nil,
                    setNames: ["Base Set", "Romance Dawn"],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil,
                    languages: []
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()
        let pokemon = try await client.cards.listPage(
            .init(
                filters: .init(
                    game: .pokemon,
                    setNames: ["Romance Dawn"],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil,
                    languages: []
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()

        #expect(selected.cards.map(\.card) == PreviewTCGCardsClient.sampleCards)
        #expect(selected.availableSetNames == ["Base Set", "Romance Dawn"])
        #expect(pokemon.cards.isEmpty)
        #expect(pokemon.availableSetNames == ["Base Set"])
    }

    @Test
    func `Set selections match exactly and preserve supplied prices`() async throws {
        let cards = PreviewTCGCardsClient.sampleCards.map {
            CardWithPrice(
                card: $0,
                price: OwnedCardPrice(cardId: $0.id, status: .unavailable, price: nil, valuation: nil),
                imageURL: nil,
                contentHash: nil,
                searchIdentifiers: nil
            )
        }
        let client = TCGClient.preview(cardsOutcome: .successWithPrices(cards))
        let selected = try await client.cards.listPage(
            .init(
                filters: .init(
                    game: nil,
                    setNames: ["Base Set"],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil,
                    languages: []
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()
        let differentlyCased = try await client.cards.listPage(
            .init(
                filters: .init(
                    game: nil,
                    setNames: ["base set"],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil,
                    languages: []
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()

        #expect(selected.cards == [cards[1]])
        #expect(differentlyCased.cards.isEmpty)
    }

    @Test
    func `Preserves explicit unavailable pricing and filters by game`() async throws {
        let cards = PreviewTCGCardsClient.sampleCards.map {
            CardWithPrice(
                card: $0,
                price: OwnedCardPrice(cardId: $0.id, status: .unavailable, price: nil, valuation: nil),
                imageURL: nil,
                contentHash: nil,
                searchIdentifiers: nil
            )
        }
        let client = TCGClient.preview(cardsOutcome: .successWithPrices(cards))
        #expect(
            try await listCards(client, game: nil, sort: nil).get().cards
                == cards
        )
        #expect(
            try await listCards(client, game: .pokemon, sort: nil).get().cards
                == cards.filter { $0.card.game == .pokemon }
        )
    }

    @Test
    func `Success seeds the configured cards`() async throws {
        let client = TCGClient.preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards))
        #expect(
            try await listCards(client, game: nil, sort: nil).get().cards.map(
                \.card
            )
                == PreviewTCGCardsClient.sampleCards
        )
    }

    @Test
    func `Lists only cards from the requested game`() async throws {
        let client = TCGClient.preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards))

        #expect(
            try await listCards(client, game: .pokemon, sort: nil).get().cards
                .map(\.card.id) == [
                    ClientTestIDs.secondary
                ]
        )
    }

    @Test
    func `Empty starts with no cards`() async throws {
        #expect(
            try await TCGClient.preview(cardsOutcome: .empty).cards.listPage(
                .init(
                    filters: .init(
                        game: nil,
                        setNames: [],
                        illustrators: [],
                        query: nil,
                        rarity: nil,
                        sort: nil,
                        tagID: nil,
                        languages: []
                    ),
                    cursor: nil,
                    collectionID: nil,
                    includesFilterOptions: true
                )
            )
            .get()
            .cards == []
        )
    }

    @Test
    func `Create appends a card`() async throws {
        let client = TCGClient.preview(cardsOutcome: .empty)
        let created = try await client.cards.create(with: previewCreatePayload).get()
        #expect(
            try await listCards(client, game: nil, sort: nil).get().cards.map(
                \.card
            ) == [
                created.card
            ]
        )
    }

    @Test
    func `Update replaces a card`() async throws {
        let client = TCGClient.preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards))
        let updated = try await client.cards.update(
            id: ClientTestIDs.primary,
            with: previewPayload
        )
        .get()
        #expect(updated.card.name == PreviewTCGCardsClient.sampleCards[0].name)
        #expect(
            try await listCards(client, game: nil, sort: nil).get().cards.first?
                .card
                == updated.card
        )
    }

    @Test
    func `Update rejects an unknown identifier`() async {
        let client = TCGClient.preview(cardsOutcome: .empty)
        await #expect(throws: UpdateCardErrors.notFound) {
            try await client.cards.update(
                id: ClientTestIDs.third,
                with: previewPayload
            )
            .get()
        }
    }

    @Test
    func `Deletion deduplicates, preserves unselected cards, and supports retries`() async throws {
        let client = TCGClient.preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards))
        let ids = [
            ClientTestIDs.primary,
            ClientTestIDs.third,
            ClientTestIDs.primary,
        ]
        #expect(
            try await client.cards.delete(ids: ids).get()
                == DeleteCardsResult(
                    deletedIDs: [ClientTestIDs.primary],
                    notFoundIDs: [ClientTestIDs.third]
                )
        )
        #expect(
            try await listCards(client, game: nil, sort: nil).get().cards.map(
                \.card.id
            ) == [
                ClientTestIDs.secondary
            ]
        )
        #expect(
            try await client.cards.delete(ids: ids).get()
                == DeleteCardsResult(
                    deletedIDs: [],
                    notFoundIDs: [
                        ClientTestIDs.primary,
                        ClientTestIDs.third,
                    ]
                )
        )
        #expect(try await client.cards.delete(ids: []).get() == DeleteCardsResult(deletedIDs: [], notFoundIDs: []))
    }

    @Test
    func `Deletion honors configured not found outcomes`() async throws {
        let client = TCGClient.preview(cardsOutcome: .notFound)
        #expect(
            try await client.cards.delete(ids: [ClientTestIDs.primary]).get()
                == DeleteCardsResult(
                    deletedIDs: [],
                    notFoundIDs: [ClientTestIDs.primary]
                )
        )
        #expect(
            try await listCards(client, game: nil, sort: nil).get().cards.count
                == 2
        )
    }

    @Test
    func `Deletion honors configured validation failures`() async {
        let issue = TCGClientValidationIssue(code: "invalid_format", path: ["card_ids", "0"], message: "Invalid UUID")
        let client = TCGClient.preview(cardsOutcome: .validationErrors([issue]))
        await #expect(throws: DeleteCardsErrors.badRequest(validations: [issue])) {
            try await client.cards.delete(ids: [ClientTestIDs.fourth]).get()
        }
    }

    @Test
    func `Validation outcome rejects create`() async {
        let issue = TCGClientValidationIssue(code: "too_small", path: ["name"], message: "Required")
        let client = TCGClient.preview(cardsOutcome: .validationErrors([issue]))
        await #expect(throws: CreateCardErrors.badRequest(validations: [issue])) {
            try await client.cards.create(with: previewCreatePayload).get()
        }
    }

    @Test
    func `Not found outcome rejects update`() async {
        let client = TCGClient.preview(cardsOutcome: .notFound)
        await #expect(throws: UpdateCardErrors.notFound) {
            try await client.cards.update(
                id: ClientTestIDs.primary,
                with: previewPayload
            )
            .get()
        }
    }

    @Test
    func `Server unavailable outcome rejects every operation`() async {
        let client = TCGClient.preview(cardsOutcome: .serverUnavailable)
        await #expect(throws: ListCardsErrors.unavailable) {
            try await listCards(client, game: nil, sort: nil).get().cards
        }
        await #expect(throws: CreateCardErrors.unavailable) {
            try await client.cards.create(with: previewCreatePayload).get()
        }
        await #expect(throws: UpdateCardErrors.unavailable) {
            try await client.cards.update(
                id: ClientTestIDs.primary,
                with: previewPayload
            )
            .get()
        }
        await #expect(throws: DeleteCardsErrors.unknown(status: 503, payload: nil, cause: nil)) {
            try await client.cards.delete(ids: [ClientTestIDs.primary]).get()
        }
    }

    private func listCards(
        _ client: TCGClient,
        game: ClientCardGame?,
        sort: CardListSort?
    ) async -> Result<CardCollectionPage, ListCardsErrors> {
        await client.cards.listPage(
            .init(
                filters: .init(
                    game: game,
                    setNames: [],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: sort,
                    tagID: nil,
                    languages: []
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
    }

}

private let previewCreatePayload = CreateCardPayload(
    pricedCardID: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1)),
    ownership: previewPayload,
    automaticPlacement: nil
)

private let previewPayload = UpdateCardPayload(
    notes: nil,
    purchases: [
        .init(
            id: nil,
            condition: .excellent,
            quantity: 1,
            purchasePrice: nil,
            currency: nil,
            automaticPriceDate: nil,
            displayPrice: nil
        )
    ],
    collectionID: nil,
    tags: nil
)
