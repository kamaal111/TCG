//
//  TCGCardsClientTests.swift
//  TCGClient
//
//  Created by Kamaal M Farah on 7/20/26.
//

import Foundation
import HTTPTypes
import KamaalAuth
import OpenAPIRuntime
import Testing

@testable import TCGClient

@Suite("TCGClient Cards Tests")
struct TCGCardsClientTests {
    @Test
    func `Replaces tags without sending ownership details`() async throws {
        let id = ClientTestIDs.responseCard
        let tag = CardTag(id: id, name: "Japan trip", colorHex: "#FDE68A")
        var response = try #require(JSONSerialization.jsonObject(with: cardDetailsJSON) as? [String: Any])
        response["tags"] = [["id": id.uuidString, "name": tag.name, "color_hex": tag.colorHex]]
        let transport = CardsRequestTransport(
            status: .ok,
            body: try JSONSerialization.data(withJSONObject: response),
            fails: false
        )
        let saved = try await makeClient(transport: transport).cards.replaceTags(id: id, selections: [.existing(id)])
            .get()
        let request = try #require(await transport.request)
        let body = try #require(request.body)
        let wire = try #require(JSONSerialization.jsonObject(with: body) as? [String: [[String: String]]])

        #expect(request.method == .put)
        #expect(request.path == "/app-api/cards/\(id.uuidString.lowercased())/tags")
        #expect(request.operationID == "replaceCardTags")
        #expect(wire == ["tags": [["id": id.uuidString.lowercased()]]])
        #expect(saved.card.tags == [tag])
    }

    @Test
    func `Lists tag pages with the generated operation`() async throws {
        let id = ClientTestIDs.responseCard
        let body = Data(
            """
            {"entries":[{"id":"\(id.uuidString)","name":"Japan trip","color_hex":"#FDE68A"}],"next_cursor":"page-two"}
            """.utf8
        )
        let transport = CardsRequestTransport(status: .ok, body: body, fails: false)
        let page = try await makeClient(transport: transport).cards.listTags(query: "Japan", cursor: "page-one").get()
        let request = try #require(await transport.request)
        let path = try #require(request.path)
        let url = try #require(URLComponents(string: "https://example.com\(path)"))

        #expect(request.method == .get)
        #expect(request.operationID == "listCardTags")
        #expect(url.path == "/app-api/cards/tags")
        #expect(url.queryItems?.contains(URLQueryItem(name: "query", value: "Japan")) == true)
        #expect(url.queryItems?.contains(URLQueryItem(name: "cursor", value: "page-one")) == true)
        #expect(
            page
                == CardTagsPage(
                    entries: [.init(id: id, name: "Japan trip", colorHex: "#FDE68A")],
                    nextCursor: "page-two"
                )
        )
    }

    @Test
    func `Maps tag list validation and authentication errors`() async {
        let invalid = CardsRequestTransport(status: .badRequest, body: validationJSON, fails: false)
        let badRequest = await makeClient(transport: invalid).cards.listTags(query: nil, cursor: "invalid")
        #expect(throws: ListCardTagsError.badRequest([validationIssue])) { try badRequest.get() }

        let unauthenticated = CardsRequestTransport(
            status: .unauthorized,
            body: errorJSON(code: "SESSION_NOT_FOUND"),
            fails: false
        )
        let unauthorized = await makeClient(transport: unauthenticated).cards.listTags(query: nil, cursor: nil)
        #expect(throws: ListCardTagsError.unauthorized) { try unauthorized.get() }
    }

    @Test
    func `Updates a reusable tag with the generated operation`() async throws {
        let id = ClientTestIDs.responseCard
        let values = NewCardTag(name: "Japan 2026", colorHex: "#172554")
        let tag = CardTag(id: id, name: values.name, colorHex: values.colorHex)
        let transport = CardsRequestTransport(status: .ok, body: try JSONEncoder().encode(tag), fails: false)
        let saved = try await makeClient(transport: transport).cards.updateTag(id: id, with: values).get()
        let request = try #require(await transport.request)
        let body = try #require(request.body)

        #expect(request.method == .put)
        #expect(request.path == "/app-api/cards/tags/\(id.uuidString.lowercased())")
        #expect(request.operationID == "updateCardTag")
        #expect(try JSONDecoder().decode(NewCardTag.self, from: body) == values)
        #expect(saved == tag)
    }

    @Test(
        arguments: [
            (HTTPResponse.Status.unauthorized, "SESSION_NOT_FOUND", UpdateCardTagError.unauthorized),
            (.notFound, "CARD_TAG_NOT_FOUND", .notFound),
            (.serviceUnavailable, "UNAVAILABLE", .unavailable),
        ]
    )
    func `Maps tag update status errors`(
        status: HTTPResponse.Status,
        code: String,
        expected: UpdateCardTagError
    ) async {
        let transport = CardsRequestTransport(status: status, body: errorJSON(code: code), fails: false)
        let result = await makeClient(transport: transport).cards.updateTag(
            id: ClientTestIDs.responseCard,
            with: .init(name: "Japan 2026", colorHex: "#172554")
        )
        #expect(throws: expected) { try result.get() }
    }

    @Test
    func `Maps tag update validation issues`() async {
        let transport = CardsRequestTransport(status: .badRequest, body: validationJSON, fails: false)
        let result = await makeClient(transport: transport).cards.updateTag(
            id: ClientTestIDs.responseCard,
            with: .init(name: "", colorHex: "#172554")
        )
        #expect(throws: UpdateCardTagError.badRequest([validationIssue])) { try result.get() }
    }

    @Test
    func `Writes mixed tag selections and retains tags through card decoding and price refresh`() async throws {
        let id = ClientTestIDs.responseCard
        let trip = CardTag(id: id, name: "Japan trip", colorHex: "#FDE68A")
        let tags: [CardTagSelection] = [.existing(id), .new(.init(name: "Travel", colorHex: "#172554"))]
        var response = try #require(JSONSerialization.jsonObject(with: cardJSON) as? [String: Any])
        response["tags"] = [["id": id.uuidString, "name": trip.name, "color_hex": trip.colorHex]]
        let transport = CardsRequestTransport(
            status: .ok,
            body: try JSONSerialization.data(withJSONObject: response),
            fails: false
        )
        let written = UpdateCardPayload(notes: nil, purchases: payload.purchases, collectionID: nil, tags: tags)
        let card = try await makeClient(transport: transport).cards.update(id: id, with: written).get().card
        let request = try #require(await transport.request)
        let body = try #require(request.body)

        let wire = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let sentTags = try #require(wire["tags"] as? [[String: String]])
        #expect(
            sentTags == [
                ["id": id.uuidString.lowercased()],
                ["name": "Travel", "color_hex": "#172554"],
            ]
        )
        #expect(card.tags == [trip])
        #expect(card.replacingDisplay(with: nil).tags == [trip])
        #expect(try JSONDecoder().decode(Card.self, from: JSONEncoder().encode(card)).tags == [trip])
        #expect(expectedCard.tags.isEmpty)
    }

    @Test
    func `Decodes an English alias on collection pages and still decodes legacy stored cards`() async throws {
        let body = Data(
            """
            {"entries":[\(shiftryOwnedCardJSON)],"next_cursor":null,"available_set_names":["Cyber Judge"],
             "available_illustrators":[]}
            """.utf8
        )
        let transport = CardsRequestTransport(status: .ok, body: body, fails: false)
        let page = try await makeClient(transport: transport).cards.listPage(
            .init(
                filters: .init(
                    game: .pokemon,
                    setNames: [],
                    illustrators: [],
                    query: "Shiftry",
                    rarity: nil,
                    sort: nil,
                    tagID: nil
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()
        let card = try #require(page.cards.first?.card)
        #expect(card.name == "ダーテング")
        #expect(card.englishSearchAlias == "Shiftry")
        #expect(card.replacingDisplay(with: nil).matchesSearch("shiftry"))
        #expect(card.matchesSearch("ダーテング"))

        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(card)) as? [String: Any])
        saved.removeValue(forKey: "english_search_alias")
        let legacy = try JSONDecoder().decode(Card.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(legacy.englishSearchAlias == nil)
        #expect(legacy.tags.isEmpty)
        #expect(legacy.matchesSearch("ダーテング"))
        #expect(legacy.matchesSearch("Cyber Judge"))
        #expect(legacy.matchesSearch("072/071"))
        #expect(!legacy.matchesSearch("Shiftry"))
    }

    @Test
    func `Serializes repeated illustrator filters and decodes complete choices`() async throws {
        let body = Data(
            """
            {"entries":[],"next_cursor":null,"available_set_names":[],"available_illustrators":["Akira Egawa","Mitsuhiro Arita"]}
            """.utf8
        )
        let transport = CardsRequestTransport(status: .ok, body: body, fails: false)
        let page = try await makeClient(transport: transport).cards.listPage(
            .init(
                filters: .init(
                    game: .pokemon,
                    setNames: [],
                    illustrators: ["Mitsuhiro Arita", "Akira Egawa"],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()
        let request = try #require(await transport.request)
        let path = try #require(request.path)
        let url = try #require(URLComponents(string: "https://example.com\(path)"))
        let query = try #require(url.queryItems)
        #expect(query.filter { $0.name == "illustrator" }.map(\.value) == ["Akira Egawa", "Mitsuhiro Arita"])
        #expect(page.availableIllustrators == ["Akira Egawa", "Mitsuhiro Arita"])
    }

    @Test
    func `Creates an owned card with a catalog reference`() async throws {
        let transport = CardsRequestTransport(status: .created, body: cardJSON, fails: false)
        let input = CreateCardPayload(
            printing: .catalog(.init(game: .onePiece, pricingID: "OP01-003", setID: "op01")),
            ownership: payload,
            automaticPlacement: nil
        )
        _ = try await makeClient(transport: transport).cards.create(with: input).get()
        let request = try #require(await transport.request)
        let body = try #require(request.body)
        #expect(request.method == .post)
        #expect(request.path == "/app-api/cards")
        #expect(request.operationID == "post/app-api/cards")
        let sent = try JSONDecoder().decode(Components.Schemas.CreateCard.self, from: body)
        #expect(sent.catalogPrinting == input.catalogPrinting?.generated)
        #expect(sent.pricedCardId == nil)
    }

    @Test(arguments: ["id", "collection_id", "purchase_id", "price_card_id"])
    func `Rejects malformed UUID identities from API responses`(field: String) async throws {
        var wire = try #require(JSONSerialization.jsonObject(with: cardJSON) as? [String: Any])
        switch field {
        case "purchase_id":
            var purchases = try #require(wire["purchases"] as? [[String: Any]])
            purchases[0]["id"] = "not-a-uuid"
            wire["purchases"] = purchases
        case "price_card_id":
            var price = try #require(wire["price"] as? [String: Any])
            price["card_id"] = "not-a-uuid"
            wire["price"] = price
        default:
            wire[field] = "not-a-uuid"
        }
        let transport = CardsRequestTransport(
            status: .created,
            body: try JSONSerialization.data(withJSONObject: wire),
            fails: false
        )
        let result = await makeClient(transport: transport).cards.create(
            with: .init(printing: .pricedCard(ClientTestIDs.responseCard), ownership: payload, automaticPlacement: nil)
        )
        guard case .failure(.unknown(let status, _, let cause)) = result else {
            Issue.record("A malformed UUID response must fail instead of creating a card.")
            return
        }
        #expect(status == 503)
        #expect(cause as? UUIDCodingError == .invalidUUID("not-a-uuid"))
    }

    @Test
    func `Purchase display amounts do not replace original travel costs in save requests`() async throws {
        let body = Data(
            """
            {"id":"00000000-0000-4000-8000-000000000080","game":"one_piece","name":"Luffy","set_name":"Romance Dawn",
             "card_number":"OP01-003","notes":null,"display_currency":"EUR",
             "created_at":"2026-10-16T10:00:00.000Z","updated_at":"2026-10-16T10:00:00.000Z",
             "purchase_price_change_percent":null,
             "purchases":[{"id":"00000000-0000-4000-8000-000000000081","condition":"near_mint","quantity":2,
               "purchase_price":"1500.000000","currency":"JPY","automatic_price_date":null,
               "display_price":{"amount":"10.000000","amount_text":"€ 10,00","currency":"EUR",
                 "conversion_unavailable":false}}],
             "price":{"card_id":"00000000-0000-4000-8000-000000000080","status":"no_price"}}
            """.utf8
        )
        let transport = CardsRequestTransport(status: .created, body: body, fails: false)
        let selectedID = try #require(UUID(uuidString: "550e8400-e29b-41d4-a716-446655440000"))
        let input = CreateCardPayload(
            printing: .pricedCard(selectedID),
            ownership: .init(
                notes: nil,
                purchases: [
                    .init(
                        id: nil,
                        condition: .nearMint,
                        quantity: 2,
                        purchasePrice: 1500,
                        currency: .jpy,
                        automaticPriceDate: nil,
                        displayPrice: nil
                    )
                ],
                collectionID: nil,
                tags: nil
            ),
            automaticPlacement: nil
        )
        let client = makeClient(transport: transport)
        let result = try await client.cards.create(with: input).get()
        let purchase = try #require(result.card.purchases.first)
        #expect(result.card.displayCurrency == .eur)
        #expect(purchase.purchasePrice == 1500)
        #expect(purchase.currency == .jpy)
        #expect(purchase.displayPrice?.amountText == "€ 10,00")
        #expect(purchase.displayPrice?.currency == .eur)
        #expect(purchase.displayPrice?.conversionUnavailable == false)
        let request = try #require(await transport.request)
        let requestBody = try #require(request.body)
        #expect(request.method == .post)
        #expect(request.path == "/app-api/cards")
        #expect(request.operationID == "post/app-api/cards")
        let sent = try JSONDecoder().decode(Components.Schemas.CreateCard.self, from: requestBody)
        #expect(sent.pricedCardId == selectedID.uuidString.lowercased())
        #expect(sent.purchases.first?.purchasePrice == "1500")
        #expect(sent.purchases.first?.currency?.rawValue == "JPY")
    }

    @Test
    func `Exports every card through the pricing independent operation`() async throws {
        let transport = CardsRequestTransport(
            status: .ok,
            body: pageJSON(id: expectedCard.id, cursor: nil),
            fails: false
        )
        let cards = try await makeClient(transport: transport).cards.exportCards().get()
        let request = try #require(await transport.request)
        #expect(request.method == .get)
        #expect(request.path == "/app-api/cards/export")
        #expect(request.operationID == "get/app-api/cards/export")
        #expect(cards == [expectedCard])
    }

    @Test(arguments: Currency.allCases)
    func `Imports exact purchase costs with the generated operation`(currency: Currency) async throws {
        let transport = CardsRequestTransport(
            status: .ok,
            body: Data(
                """
                {"imported_count":1,"updated_count":0,"skipped_count":0}
                """.utf8
            ),
            fails: false
        )
        let source = Card(
            id: UUID(uuid: (85, 14, 132, 0, 226, 155, 65, 212, 167, 22, 68, 102, 85, 68, 0, 0)),
            game: expectedCard.game,
            name: expectedCard.name,
            setName: expectedCard.setName,
            cardNumber: expectedCard.cardNumber,
            notes: nil,
            createdAt: expectedCard.createdAt.addingTimeInterval(0.125),
            updatedAt: expectedCard.updatedAt,
            purchases: [
                .init(
                    id: UUID(uuid: (85, 14, 132, 0, 226, 155, 65, 212, 167, 22, 68, 102, 85, 68, 0, 1)),
                    condition: .nearMint,
                    quantity: 2,
                    purchasePrice: Decimal(string: "3.123456"),
                    currency: currency,
                    automaticPriceDate: "2026-07-20",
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
            tags: []
        )
        let input = ImportCardsPayload(cards: [.init(card: source, pricedCardID: ClientTestIDs.responseCard)])
        let result = try await makeClient(transport: transport).cards.importCards(input).get()
        let request = try #require(await transport.request)
        let body = try #require(request.body)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return try #require(formatter.date(from: value))
        }
        let decoded = try decoder.decode(ImportCardsPayload.self, from: body)
        #expect(request.method == .post)
        #expect(request.path == "/app-api/cards/import")
        #expect(request.operationID == "post/app-api/cards/import")
        #expect(decoded == input)
        #expect(
            result
                == .init(
                    importedCount: 1,
                    updatedCount: 0,
                    skippedCount: 0,
                    allocationAdjustments: nil
                )
        )
    }

    @Test
    func `Import reports indexed validation errors`() async {
        let issue = TCGClientValidationIssue(
            code: "invalid_format",
            path: ["cards", "0", "purchases", "0", "automatic_price_date"],
            message: "Invalid ISO date"
        )
        let transport = CardsRequestTransport(
            status: .badRequest,
            body: Data(
                """
                {
                  "message": "Invalid payload", "code": "INVALID_PAYLOAD",
                  "context": {"validations": [{
                    "code": "invalid_format",
                    "path": ["cards", "0", "purchases", "0", "automatic_price_date"],
                    "message": "Invalid ISO date"
                  }]}
                }
                """.utf8
            ),
            fails: false
        )
        await #expect(throws: CardBackupErrors.badRequest(validations: [issue])) {
            try await makeClient(transport: transport).cards.importCards(.init(cards: [])).get()
        }
    }

    @Test
    func `Undecodable HTTP 400 remains an import rejection`() async {
        let transport = CardsRequestTransport(status: .badRequest, body: Data("not JSON".utf8), fails: false)

        await #expect(throws: CardBackupErrors.badRequest(validations: [])) {
            try await makeClient(transport: transport).cards.importCards(.init(cards: [])).get()
        }
    }

    @Test
    func `Undecodable HTTP 500 retains the server failure status`() async {
        let transport = CardsRequestTransport(status: .internalServerError, body: Data("not JSON".utf8), fails: false)

        await #expect(throws: CardBackupErrors.unknown(status: 500)) {
            try await makeClient(transport: transport).cards.importCards(.init(cards: [])).get()
        }
    }

    @Test
    func `Invalid HTTP 200 import response is not a connection failure`() async {
        let transport = CardsRequestTransport(status: .ok, body: Data("{}".utf8), fails: false)

        await #expect(throws: CardBackupErrors.invalidResponse(status: 200)) {
            try await makeClient(transport: transport).cards.importCards(.init(cards: [])).get()
        }
    }

    @Test
    func `Import request without a server response does not invent an HTTP status`() async {
        let transport = CardsRequestTransport(status: .ok, body: Data(), fails: true)

        await #expect(throws: CardBackupErrors.requestFailed) {
            try await makeClient(transport: transport).cards.importCards(.init(cards: [])).get()
        }
    }

    @Test
    func `Backup operations map expired sessions`() async {
        let exportTransport = CardsRequestTransport(
            status: .unauthorized,
            body: errorJSON(code: "SESSION_NOT_FOUND"),
            fails: false
        )
        let importTransport = CardsRequestTransport(
            status: .unauthorized,
            body: errorJSON(code: "SESSION_NOT_FOUND"),
            fails: false
        )
        await #expect(throws: CardBackupErrors.unauthorized) {
            try await makeClient(transport: exportTransport).cards.exportCards().get()
        }
        await #expect(throws: CardBackupErrors.unauthorized) {
            try await makeClient(transport: importTransport).cards.importCards(.init(cards: [])).get()
        }
    }

    @Test
    func `Import preserves an undocumented status`() async {
        let transport = CardsRequestTransport(status: .init(code: 418), body: Data("{}".utf8), fails: false)
        await #expect(throws: CardBackupErrors.unknown(status: 418)) {
            try await makeClient(transport: transport).cards.importCards(.init(cards: [])).get()
        }
    }

    @Test
    func `Import maps internal server failures as status 500`() async {
        let transport = CardsRequestTransport(
            status: .internalServerError,
            body: errorJSON(code: "INTERNAL_SERVER_ERROR"),
            fails: false
        )
        await #expect(throws: CardBackupErrors.unknown(status: 500)) {
            try await makeClient(transport: transport).cards.importCards(.init(cards: [])).get()
        }
    }

    @Test
    func `Export maps connection and malformed response failures`() async {
        let offline = CardsRequestTransport(status: .ok, body: Data(), fails: true)
        let malformed = CardsRequestTransport(status: .ok, body: Data("{}".utf8), fails: false)
        await #expect(throws: CardBackupErrors.unknown(status: 503)) {
            try await makeClient(transport: offline).cards.exportCards().get()
        }
        await #expect(throws: CardBackupErrors.unknown(status: 503)) {
            try await makeClient(transport: malformed).cards.exportCards().get()
        }
    }

    @Test
    func `Lists cards through the generated operation`() async throws {
        let transport = CardsRequestTransport(status: .ok, body: cardsListJSON, fails: false)
        let cards = try await makeClient(transport: transport).cards.listPage(
            .init(
                filters: .init(
                    game: .pokemon,
                    setNames: [],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get().cards
        let request = try #require(await transport.request)

        #expect(request.method == .get)
        #expect(request.path == "/app-api/cards?game=pokemon")
        #expect(request.operationID == "get/app-api/cards")
        #expect(
            cards == [
                CardWithPrice(
                    card: expectedCard,
                    price: nil,
                    imageURL: nil,
                    contentHash: nil,
                    searchIdentifiers: nil
                )
            ]
        )
    }

    @Test
    func `Combines tag filtering, search, and sorting in the generated list request`() async throws {
        let transport = CardsRequestTransport(status: .ok, body: cardsListJSON, fails: false)
        let page = try await makeClient(transport: transport).cards.listPage(
            .init(
                filters: .init(
                    game: nil,
                    setNames: [],
                    illustrators: [],
                    query: "Luffy %_",
                    rarity: nil,
                    sort: .priceDescending,
                    tagID: ClientTestIDs.responseCard
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()
        let request = try #require(await transport.request)
        let path = try #require(request.path)
        let components = try #require(URLComponents(string: "https://example.com\(path)"))
        #expect(
            components.queryItems == [
                URLQueryItem(name: "sort", value: "price_desc"),
                URLQueryItem(name: "tag_id", value: ClientTestIDs.responseCard.uuidString.lowercased()),
                URLQueryItem(name: "query", value: "Luffy %_"),
            ]
        )
        #expect(page.cards.map(\.card.id) == [expectedCard.id])
    }

    @Test
    func `Lists repeated sets with encoded names and complete set choices`() async throws {
        let transport = CardsRequestTransport(status: .ok, body: cardsListJSON, fails: false)
        let collection = try await makeClient(transport: transport).cards.listPage(
            .init(
                filters: .init(
                    game: .pokemon,
                    setNames: ["Base Set", "Special, Set & + 日本語"],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()
        let request = try #require(await transport.request)
        let path = try #require(request.path)
        let url = try #require(URLComponents(string: "https://example.com\(path)"))
        let query = try #require(url.queryItems)

        #expect(query.filter { $0.name == "game" }.map(\.value) == ["pokemon"])
        #expect(query.filter { $0.name == "set_name" }.map(\.value) == ["Base Set", "Special, Set & + 日本語"])
        #expect(
            collection.cards == [
                CardWithPrice(
                    card: expectedCard,
                    price: nil,
                    imageURL: nil,
                    contentHash: nil,
                    searchIdentifiers: nil
                )
            ]
        )
        #expect(collection.availableSetNames == ["Base Set", "Crown Zenith"])
    }

    @Test
    func `Empty set selection omits the query parameter`() async throws {
        let transport = CardsRequestTransport(status: .ok, body: cardsListJSON, fails: false)
        let collection = try await makeClient(transport: transport).cards.listPage(
            .init(
                filters: .init(
                    game: nil,
                    setNames: [],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()

        #expect(await transport.request?.path == "/app-api/cards")
        #expect(collection.availableSetNames == ["Base Set", "Crown Zenith"])
    }

    @Test
    func `Preserves list validation failures as status 400`() async {
        let transport = CardsRequestTransport(status: .badRequest, body: validationJSON, fails: false)
        await #expect(throws: ListCardsErrors.unknown(status: 400, payload: nil, cause: nil)) {
            try await makeClient(transport: transport).cards.listPage(
                .init(
                    filters: .init(
                        game: nil,
                        setNames: [""],
                        illustrators: [],
                        query: nil,
                        rarity: nil,
                        sort: nil,
                        tagID: nil
                    ),
                    cursor: nil,
                    collectionID: nil,
                    includesFilterOptions: true
                )
            )
            .get()
        }
    }

    @Test
    func `Distinguishes a deleted collection from other list failures`() async {
        let transport = CardsRequestTransport(
            status: .notFound,
            body: errorJSON(code: "COLLECTION_NOT_FOUND"),
            fails: false
        )
        await #expect(throws: ListCardsErrors.collectionNotFound) {
            try await makeClient(transport: transport).cards.listPage(
                .init(
                    filters: .init(
                        game: nil,
                        setNames: [],
                        illustrators: [],
                        query: nil,
                        rarity: nil,
                        sort: nil,
                        tagID: nil
                    ),
                    cursor: nil,
                    collectionID: ClientTestIDs.responseCard,
                    includesFilterOptions: true
                )
            )
            .get()
        }
    }

    @Test
    func `Reads owned details without a market price`() async throws {
        let transport = CardsRequestTransport(status: .ok, body: cardDetailsJSON, fails: false)
        let card = try await makeClient(transport: transport).cards.details(id: expectedCard.id).get()
        let request = try #require(await transport.request)
        #expect(request.method == .get)
        #expect(request.path == "/app-api/cards/00000000-0000-4000-8000-000000000010")
        #expect(request.operationID == "getOwnedCard")
        #expect(card.card == expectedCard)
        #expect(card.price == nil)
    }

    @Test
    func `Decodes a cached pending placeholder as a card whose price has not loaded`() throws {
        struct LegacyEntry: Encodable {
            let card: Card
            let price: OwnedCardPrice
        }

        let cached = LegacyEntry(
            card: expectedCard,
            price: OwnedCardPrice(cardId: expectedCard.id, status: .pending, price: nil, valuation: nil)
        )
        let data = try JSONEncoder().encode(cached)
        let entry = try JSONDecoder().decode(CardWithPrice.self, from: data)

        #expect(entry.card == expectedCard)
        #expect(entry.price == nil)
    }

    @Test
    func `Maps a confirmed missing owned card`() async {
        let transport = CardsRequestTransport(status: .notFound, body: errorJSON(code: "CARD_NOT_FOUND"), fails: false)
        await #expect(throws: OwnedCardReadError.notFound) {
            try await makeClient(transport: transport).cards.details(id: expectedCard.id).get()
        }
    }

    @Test
    func `Posts owned IDs to the generated pricing operation`() async throws {
        let body = Data(
            """
            {"prices":[{
              "id":"00000000-0000-4000-8000-000000000010","updated_at":"2026-07-20T10:30:00.000Z",
              "purchases":[],"purchase_price_change_percent":null,
              "price":{"card_id":"00000000-0000-4000-8000-000000000010","status":"no_price"}
            }]}
            """.utf8
        )
        let transport = CardsRequestTransport(status: .ok, body: body, fails: false)
        let prices = try await makeClient(transport: transport).cards.prices(ids: [expectedCard.id]).get()
        let request = try #require(await transport.request)
        let data = try #require(request.body)
        let sent = try JSONDecoder().decode(Components.Schemas.OwnedCardPricesRequest.self, from: data)
        #expect(request.method == .post)
        #expect(request.path == "/app-api/cards/prices")
        #expect(request.operationID == "getOwnedCardPrices")
        #expect(sent.cardIds == [expectedCard.id.uuidString.lowercased()])
        #expect(prices.map(\.price) == [expectedPrice])
    }

    @Test
    func `Maps a missing list session to unauthorized`() async {
        let transport = CardsRequestTransport(
            status: .unauthorized,
            body: errorJSON(code: "SESSION_NOT_FOUND"),
            fails: false
        )
        let result = await makeClient(transport: transport).cards.listPage(
            .init(
                filters: .init(
                    game: nil,
                    setNames: [],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )

        #expect(throws: ListCardsErrors.unauthorized) { try result.get() }
    }

    @Test
    func `Preserves undocumented list statuses`() async {
        let transport = CardsRequestTransport(status: .init(code: 418), body: Data("{}".utf8), fails: false)
        let result = await makeClient(transport: transport).cards.listPage(
            .init(
                filters: .init(
                    game: nil,
                    setNames: [],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil
                ),
                cursor: nil,
                collectionID: nil,
                includesFilterOptions: true
            )
        )

        await #expect(throws: ListCardsErrors.unknown(status: 418, payload: nil, cause: nil)) {
            try result.get()
        }
    }

    @Test
    func `Creates a card with a snake case payload`() async throws {
        let transport = CardsRequestTransport(status: .created, body: cardJSON, fails: false)
        let card = try await makeClient(transport: transport).cards
            .create(
                with: .init(
                    printing: .pricedCard(ClientTestIDs.responseCard),
                    ownership: payload,
                    automaticPlacement: nil
                )
            )
            .get()
        let request = try #require(await transport.request)
        let body = try #require(request.body)

        #expect(request.method == .post)
        #expect(request.path == "/app-api/cards")
        #expect(request.operationID == "post/app-api/cards")
        #expect(
            try JSONDecoder().decode(CreateCardPayload.self, from: body)
                == .init(printing: .pricedCard(ClientTestIDs.responseCard), ownership: payload, automaticPlacement: nil)
        )
        #expect(card.card == expectedCard)
        #expect(card.card.notes == nil)
        #expect(card.price == expectedPrice)
    }

    @Test
    func `Maps create validation errors`() async {
        let transport = CardsRequestTransport(status: .badRequest, body: validationJSON, fails: false)
        let result = await makeClient(transport: transport).cards.create(
            with: .init(printing: .pricedCard(ClientTestIDs.responseCard), ownership: payload, automaticPlacement: nil)
        )

        #expect(throws: CreateCardErrors.badRequest(validations: [validationIssue])) {
            try result.get()
        }
    }

    @Test
    func `Updates a card and encodes the path identifier`() async throws {
        let transport = CardsRequestTransport(status: .ok, body: cardJSON, fails: false)
        let card = try await makeClient(transport: transport).cards.update(
            id: ClientTestIDs.responseCard,
            with: payload
        )
        .get()
        let request = try #require(await transport.request)

        #expect(request.method == .put)
        #expect(request.path == "/app-api/cards/00000000-0000-4000-8000-000000000010")
        #expect(request.operationID == "put/app-api/cards/{cardId}")
        let body = try #require(request.body)
        #expect(try JSONDecoder().decode(UpdateCardPayload.self, from: body) == payload)
        let wire = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(Set(wire.keys) == ["purchases"])
        #expect(card.card == expectedCard)
        #expect(card.price == expectedPrice)
    }

    @Test
    func `Disambiguates missing cards from missing sessions on update`() async {
        let missingCard = CardsRequestTransport(
            status: .notFound,
            body: errorJSON(code: "CARD_NOT_FOUND"),
            fails: false
        )
        let missingSession = CardsRequestTransport(
            status: .unauthorized,
            body: errorJSON(code: "SESSION_NOT_FOUND"),
            fails: false
        )

        await #expect(throws: UpdateCardErrors.notFound) {
            try await makeClient(transport: missingCard).cards.update(
                id: ClientTestIDs.responseCard,
                with: payload
            )
            .get()
        }
        await #expect(throws: UpdateCardErrors.unauthorized) {
            try await makeClient(transport: missingSession).cards.update(
                id: ClientTestIDs.responseCard,
                with: payload
            )
            .get()
        }
    }

    @Test
    func `Maps update validation errors`() async {
        let transport = CardsRequestTransport(status: .badRequest, body: validationJSON, fails: false)

        await #expect(throws: UpdateCardErrors.badRequest(validations: [validationIssue])) {
            try await makeClient(transport: transport).cards.update(
                id: ClientTestIDs.responseCard,
                with: payload
            )
            .get()
        }
    }

    @Test(arguments: Currency.allCases)
    func `Creates purchases with every supported currency`(currency: Currency) async throws {
        let input = try purchasePayload(id: nil, currency: currency)
        let transport = CardsRequestTransport(status: .created, body: purchaseCardJSON, fails: false)
        _ = try await makeClient(transport: transport).cards
            .create(
                with: .init(
                    printing: .pricedCard(ClientTestIDs.responseCard),
                    ownership: input,
                    automaticPlacement: nil
                )
            )
            .get()
        let request = try #require(await transport.request)
        let body = try #require(request.body)
        let sent = try JSONDecoder().decode(Components.Schemas.UpdateCard.self, from: body)
        let purchase = try #require(sent.purchases.first)
        #expect(purchase.currency?.rawValue == currency.rawValue)
    }

    @Test
    func `Creates purchases and decodes exact prices`() async throws {
        let input = try purchasePayload(id: nil, currency: .usd)
        let transport = CardsRequestTransport(status: .created, body: purchaseCardJSON, fails: false)
        let saved = try await makeClient(transport: transport).cards
            .create(
                with: .init(
                    printing: .pricedCard(ClientTestIDs.responseCard),
                    ownership: input,
                    automaticPlacement: nil
                )
            )
            .get()
        let request = try #require(await transport.request)
        #expect(request.operationID == "post/app-api/cards")
        try assertPurchasePayload(request, expectedID: nil)
        try assertPurchaseResponse(saved)
    }

    @Test
    func `Updates purchases and decodes exact prices`() async throws {
        let id = UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 1, 36))
        let input = try purchasePayload(id: id, currency: .usd)
        let transport = CardsRequestTransport(status: .ok, body: purchaseCardJSON, fails: false)
        let saved = try await makeClient(transport: transport).cards.update(
            id: ClientTestIDs.responseCard,
            with: input
        )
        .get()
        let request = try #require(await transport.request)
        #expect(request.operationID == "put/app-api/cards/{cardId}")
        try assertPurchasePayload(request, expectedID: id)
        try assertPurchaseResponse(saved)
    }

    @Test
    func `Deletion uses one generated request and decodes partial success`() async throws {
        let transport = CardsRequestTransport(
            status: .ok,
            body: Data(
                """
                {"deleted_ids":["00000000-0000-4000-8000-000000000020"],"not_found_ids":["00000000-0000-4000-8000-000000000022"]}
                """.utf8
            ),
            fails: false
        )
        let ids = [
            ClientTestIDs.purchase,
            ClientTestIDs.newPurchase,
            ClientTestIDs.purchase,
        ]
        let result = try await makeClient(transport: transport).cards.delete(ids: ids).get()
        let request = try #require(await transport.request)
        let body = try #require(request.body)

        #expect(request.method == .delete)
        #expect(request.path == "/app-api/cards")
        #expect(request.operationID == "delete/app-api/cards")
        #expect(try JSONDecoder().decode(DeleteCardsPayload.self, from: body) == DeleteCardsPayload(cardIDs: ids))
        #expect(
            result
                == DeleteCardsResult(
                    deletedIDs: [ClientTestIDs.purchase],
                    notFoundIDs: [ClientTestIDs.newPurchase]
                )
        )
    }

    @Test(arguments: [
        [], [ClientTestIDs.purchase],
        [
            ClientTestIDs.purchase,
            ClientTestIDs.secondPurchase,
        ],
    ])
    func `Deletion decodes full and empty success`(ids: [UUID]) async throws {
        let body = Data(
            """
            {"deleted_ids":\(String(decoding: try JSONEncoder().encode(ids), as: UTF8.self)),"not_found_ids":[]}
            """.utf8
        )
        let transport = CardsRequestTransport(status: .ok, body: body, fails: false)
        #expect(
            try await makeClient(transport: transport).cards.delete(ids: ids).get()
                == DeleteCardsResult(deletedIDs: ids, notFoundIDs: [])
        )
    }

    @Test
    func `Deletion maps validation failures`() async {
        let transport = CardsRequestTransport(status: .badRequest, body: validationJSON, fails: false)
        await #expect(throws: DeleteCardsErrors.badRequest(validations: [validationIssue])) {
            try await makeClient(transport: transport).cards.delete(ids: [
                ClientTestIDs.fourth
            ])
            .get()
        }
    }

    @Test
    func `Deletion maps missing sessions`() async {
        let transport = CardsRequestTransport(
            status: .unauthorized,
            body: errorJSON(code: "SESSION_NOT_FOUND"),
            fails: false
        )
        await #expect(throws: DeleteCardsErrors.unauthorized) {
            try await makeClient(transport: transport).cards.delete(ids: [
                ClientTestIDs.purchase
            ])
            .get()
        }
    }

    @Test
    func `Deletion preserves undocumented failure statuses`() async {
        let transport = CardsRequestTransport(status: .internalServerError, body: Data("{}".utf8), fails: false)
        await #expect(throws: DeleteCardsErrors.unknown(status: 500, payload: nil, cause: nil)) {
            try await makeClient(transport: transport).cards.delete(ids: [
                ClientTestIDs.purchase
            ])
            .get()
        }
    }

    @Test
    func `Deletion maps malformed responses`() async {
        let transport = CardsRequestTransport(status: .ok, body: Data("{}".utf8), fails: false)
        await #expect(throws: DeleteCardsErrors.unknown(status: 503, payload: nil, cause: nil)) {
            try await makeClient(transport: transport).cards.delete(ids: [
                ClientTestIDs.purchase
            ])
            .get()
        }
    }

    @Test
    func `Deletion maps transport failures`() async {
        let transport = CardsRequestTransport(status: .ok, body: Data(), fails: true)
        await #expect(throws: DeleteCardsErrors.unknown(status: 503, payload: nil, cause: nil)) {
            try await makeClient(transport: transport).cards.delete(ids: [
                ClientTestIDs.purchase
            ])
            .get()
        }
    }

    private func purchasePayload(id: UUID?, currency: Currency) throws -> UpdateCardPayload {
        let amount = try #require(Decimal(string: "3.123456"))
        return UpdateCardPayload(
            notes: nil,
            purchases: [
                CardPurchase(
                    id: id,
                    condition: .nearMint,
                    quantity: 2,
                    purchasePrice: amount,
                    currency: currency,
                    automaticPriceDate: nil,
                    displayPrice: nil
                )
            ],
            collectionID: nil,
            tags: nil
        )
    }

    private func assertPurchasePayload(_ request: CardsRecordedRequest, expectedID: UUID?) throws {
        let body = try #require(request.body)
        let wire = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(wire["quantities"] == nil)
        #expect(wire["purchase_batches"] == nil)
        let sent = try JSONDecoder().decode(Components.Schemas.UpdateCard.self, from: body)
        #expect(sent.purchases.count == 1)
        let purchase = try #require(sent.purchases.first)
        #expect(purchase.id == expectedID.map(UUIDCoding.encode))
        #expect(purchase.condition.rawValue == "near_mint")
        #expect(purchase.quantity == 2)
        #expect(purchase.purchasePrice == "3.123456")
        #expect(purchase.currency?.rawValue == "USD")
    }

    private func assertPurchaseResponse(_ saved: CardWithPrice) throws {
        let amount = try #require(Decimal(string: "3.123456"))
        #expect(
            saved.card.purchases == [
                CardPurchase(
                    id: UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 1, 36)),
                    condition: .nearMint,
                    quantity: 2,
                    purchasePrice: amount,
                    currency: .usd,
                    automaticPriceDate: "2026-10-08",
                    displayPrice: nil
                )
            ]
        )
        #expect(saved.card.purchasePriceChangePercent == 25)
    }

    @Test
    func `Export follows every cursor and preserves card order`() async throws {
        let transport = CardsRequestTransport(
            responses: [
                .init(
                    status: .ok,
                    body: pageJSON(id: ClientTestIDs.pageCard, cursor: "page-two")
                ),
                .init(
                    status: .ok,
                    body: pageJSON(
                        id: UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 1, 37)),
                        cursor: nil
                    )
                ),
            ],
            cancelAfterResponse: false
        )
        let cards = try await makeClient(transport: transport).cards.exportCards().get()
        #expect(
            cards.map(\.id) == [
                ClientTestIDs.pageCard,
                UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 1, 37)),
            ]
        )
        #expect(
            await transport.requests.map(\.path) == ["/app-api/cards/export", "/app-api/cards/export?cursor=page-two"]
        )
    }

    @Test
    func `Export fails when a later page fails instead of returning a partial backup`() async {
        let transport = CardsRequestTransport(
            responses: [
                .init(
                    status: .ok,
                    body: pageJSON(id: ClientTestIDs.pageCard, cursor: "page-two")
                ),
                .init(status: .internalServerError, body: errorJSON(code: "INTERNAL_SERVER_ERROR")),
            ],
            cancelAfterResponse: false
        )
        await #expect(throws: CardBackupErrors.unknown(status: 500)) {
            try await makeClient(transport: transport).cards.exportCards().get()
        }
        #expect(await transport.requests.count == 2)
    }

    @Test
    func `Export rejects a repeating cursor`() async {
        let transport = CardsRequestTransport(
            responses: [
                .init(
                    status: .ok,
                    body: pageJSON(id: ClientTestIDs.pageCard, cursor: "repeated")
                ),
                .init(
                    status: .ok,
                    body: pageJSON(
                        id: UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 1, 37)),
                        cursor: "repeated"
                    )
                ),
            ],
            cancelAfterResponse: false
        )
        await #expect(throws: CardBackupErrors.unknown(status: 503)) {
            try await makeClient(transport: transport).cards.exportCards().get()
        }
        #expect(await transport.requests.count == 2)
    }

    @Test
    func `Export cancellation stops before requesting the next page`() async {
        let transport = CardsRequestTransport(
            responses: [
                .init(
                    status: .ok,
                    body: pageJSON(
                        id: ClientTestIDs.pageCard,
                        cursor: "page-two"
                    )
                )
            ],
            cancelAfterResponse: true
        )
        let client = makeClient(transport: transport)
        let task = Task { await client.cards.exportCards() }
        await #expect(throws: CardBackupErrors.unknown(status: 503)) { try await task.value.get() }
        #expect(await transport.requests.count == 1)
    }

    @Test
    func `Listing a subsequent page preserves filters and complete set choices`() async throws {
        let transport = CardsRequestTransport(
            responses: [
                .init(
                    status: .ok,
                    body: pageJSON(
                        id: UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 1, 37)),
                        cursor: nil
                    )
                )
            ],
            cancelAfterResponse: false
        )
        let collection = try await makeClient(transport: transport).cards.listPage(
            .init(
                filters: .init(
                    game: .pokemon,
                    setNames: ["Base Set"],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil
                ),
                cursor: "page-two",
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()
        #expect(collection.cards.map(\.card.id) == [UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 1, 37))])
        #expect(collection.availableSetNames == ["Base Set", "Crown Zenith"])
        let paths = await transport.requests.compactMap(\.path)
        #expect(paths.count == 1)
        let path = try #require(paths.first)
        let url = try #require(URLComponents(string: "https://example.com\(path)"))
        #expect(url.queryItems?.first { $0.name == "cursor" }?.value == "page-two")
        #expect(url.queryItems?.first { $0.name == "game" }?.value == "pokemon")
        #expect(url.queryItems?.first { $0.name == "set_name" }?.value == "Base Set")
    }

    @Test
    func `Single page listing returns its cursor without fetching ahead`() async throws {
        let transport = CardsRequestTransport(
            responses: [
                .init(
                    status: .ok,
                    body: pageJSON(id: ClientTestIDs.pageCard, cursor: "next")
                )
            ],
            cancelAfterResponse: false
        )
        let page = try await makeClient(transport: transport).cards.listPage(
            .init(
                filters: .init(
                    game: nil,
                    setNames: [],
                    illustrators: [],
                    query: nil,
                    rarity: nil,
                    sort: nil,
                    tagID: nil
                ),
                cursor: "start",
                collectionID: nil,
                includesFilterOptions: true
            )
        )
        .get()
        #expect(page.nextCursor == "next")
        #expect(page.cards.map(\.card.id) == [ClientTestIDs.pageCard])
        #expect(page.availableSetNames == ["Base Set", "Crown Zenith"])
        #expect(await transport.requests.map(\.path) == ["/app-api/cards?cursor=start"])
    }

    @Test
    func `Single page listing maps internal server failures as status 500`() async {
        let transport = CardsRequestTransport(
            status: .internalServerError,
            body: errorJSON(code: "INTERNAL_SERVER_ERROR"),
            fails: false
        )
        await #expect(throws: ListCardsErrors.unknown(status: 500, payload: nil, cause: nil)) {
            try await makeClient(transport: transport).cards.listPage(
                .init(
                    filters: .init(
                        game: nil,
                        setNames: [],
                        illustrators: [],
                        query: nil,
                        rarity: nil,
                        sort: nil,
                        tagID: nil
                    ),
                    cursor: nil,
                    collectionID: nil,
                    includesFilterOptions: true
                )
            )
            .get()
        }
    }

    private func pageJSON(id: UUID, cursor: String?) -> Data {
        let card = String(decoding: cardJSON, as: UTF8.self)
            .replacingOccurrences(
                of: UUIDCoding.encode(expectedCard.id),
                with: UUIDCoding.encode(id)
            )
        let nextCursor = cursor.map { "\"\($0)\"" } ?? "null"
        return Data(
            """
            {
              "entries": [\(card)],
              "available_illustrators": [], "available_set_names": ["Base Set", "Crown Zenith"],
              "next_cursor": \(nextCursor)
            }
            """.utf8
        )
    }

    private func makeClient(transport: CardsRequestTransport) -> TCGClient {
        let credentials = Credentials(
            authToken: "auth-token",
            authTokenExpiryDate: .distantFuture,
            sessionToken: "session-token",
            sessionUpdateAge: 1800,
            lastSessionUpdate: .now
        )
        return TCGClient.default(
            transport: transport,
            credentialsKeychainKey: "cards-test-credentials",
            credentialsStore: InMemoryCredentialsStore(seed: try? JSONEncoder().encode(credentials))
        )
    }
}

let shiftryOwnedCardJSON = """
    {"id":"00000000-0000-4000-8000-000000000001","game":"pokemon","name":"ダーテング","set_name":"Cyber Judge",
     "card_number":"072/071","english_search_alias":"Shiftry","notes":null,"purchases":[],
     "purchase_price_change_percent":null,"created_at":"2026-11-18T10:00:00.000Z",
     "updated_at":"2026-11-18T10:00:00.000Z",
     "price":{"card_id":"00000000-0000-4000-8000-000000000001","status":"no_price"}}
    """

private actor CardsRequestTransport: ClientTransport {
    private(set) var request: CardsRecordedRequest?
    private(set) var requests: [CardsRecordedRequest] = []
    private var queuedResponses: [CardsTransportResponse]?
    private let cancelAfterResponse: Bool
    private let status: HTTPResponse.Status
    private let body: Data
    private let fails: Bool

    init(status: HTTPResponse.Status, body: Data, fails: Bool) {
        self.status = status
        self.body = body
        self.fails = fails
        self.cancelAfterResponse = false
    }

    init(responses: [CardsTransportResponse], cancelAfterResponse: Bool) {
        self.queuedResponses = responses
        self.status = .ok
        self.body = Data()
        self.fails = false
        self.cancelAfterResponse = cancelAfterResponse
    }

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL _: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        if fails { throw URLError(.notConnectedToInternet) }
        let bodyData: Data?
        if let body {
            bodyData = try await Data(collecting: body, upTo: .max)
        } else {
            bodyData = nil
        }
        let recorded = CardsRecordedRequest(
            method: request.method,
            path: request.path,
            operationID: operationID,
            body: bodyData
        )
        self.request = recorded
        requests.append(recorded)
        let response: CardsTransportResponse
        if var queue = queuedResponses {
            guard !queue.isEmpty else { throw URLError(.badServerResponse) }
            response = queue.removeFirst()
            queuedResponses = queue
        } else {
            response = .init(status: status, body: self.body)
        }
        if cancelAfterResponse { withUnsafeCurrentTask { $0?.cancel() } }
        return (
            HTTPResponse(status: response.status, headerFields: [.contentType: "application/json"]),
            HTTPBody(response.body)
        )
    }
}

private struct CardsTransportResponse: Sendable {
    let status: HTTPResponse.Status
    let body: Data
}

private struct CardsRecordedRequest: Sendable {
    let method: HTTPRequest.Method
    let path: String?
    let operationID: String
    let body: Data?
}

private let payload = UpdateCardPayload(
    notes: nil,
    purchases: [
        .init(
            id: nil,
            condition: .nearMint,
            quantity: 2,
            purchasePrice: nil,
            currency: nil,
            automaticPriceDate: nil,
            displayPrice: nil
        )
    ],
    collectionID: nil,
    tags: nil
)

private let expectedCard = Card(
    id: ClientTestIDs.responseCard,
    game: .onePiece,
    name: "Monkey D. Luffy",
    setName: "Romance Dawn",
    cardNumber: "OP01-003",
    notes: nil,
    createdAt: Date(timeIntervalSince1970: 1_784_543_400),
    updatedAt: Date(timeIntervalSince1970: 1_784_543_400),
    purchases: [
        .init(
            id: ClientTestIDs.updatedCard,
            condition: .nearMint,
            quantity: 2,
            purchasePrice: nil,
            currency: nil,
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
    tags: []
)

private let expectedPrice = OwnedCardPrice(
    cardId: ClientTestIDs.responseCard,
    status: .noPrice,
    price: nil,
    valuation: nil
)

private let cardJSON = Data(
    """
    {
      "id": "00000000-0000-4000-8000-000000000010", "game": "one_piece", "name": "Monkey D. Luffy",
      "set_name": "Romance Dawn", "card_number": "OP01-003", "notes": null,
      "purchases": [{"id":"00000000-0000-4000-8000-000000000011","condition":"near_mint","quantity":2,"purchase_price":null,"currency":null,"automatic_price_date":null}], "purchase_price_change_percent": null,
      "created_at": "2026-07-20T10:30:00.000Z", "updated_at": "2026-07-20T10:30:00.000Z",
      "price": {"card_id": "00000000-0000-4000-8000-000000000010", "status": "no_price"}
    }
    """.utf8
)
private let cardDetailsJSON = Data(
    String(decoding: cardJSON, as: UTF8.self)
        .replacingOccurrences(
            of: ",\n  \"price\": {\"card_id\": \"00000000-0000-4000-8000-000000000010\", \"status\": \"no_price\"}",
            with: ""
        ).utf8
)
private let cardsListJSON = Data(
    """
    {
      "entries": [\(String(decoding: cardDetailsJSON, as: UTF8.self))],
      "available_illustrators": [], "available_set_names": ["Base Set", "Crown Zenith"],
      "next_cursor": null
    }
    """.utf8
)
private let validationIssue = TCGClientValidationIssue(code: "too_small", path: ["name"], message: "Required")
private let validationJSON = Data(
    """
    {"message":"Invalid payload","code":"INVALID_PAYLOAD","context":{"validations":[{"code":"too_small","path":["name"],"message":"Required"}]}}
    """.utf8
)
private func errorJSON(code: String) -> Data {
    Data(
        """
        {
          "message": "Not found", "code": "\(code)"
        }
        """.utf8
    )
}

private let purchaseCardJSON = Data(
    """
    {
      "id": "00000000-0000-4000-8000-000000000010", "game": "one_piece", "name": "Monkey D. Luffy",
      "set_name": "Romance Dawn", "card_number": "OP01-003", "notes": null,
      "purchases": [{"id": "00000000-0000-4000-8000-000000000124", "condition": "near_mint", "quantity": 2,
        "purchase_price": "3.123456", "currency": "USD", "automatic_price_date": "2026-10-08"}],
      "purchase_price_change_percent": 25,
      "created_at": "2026-07-20T10:30:00.000Z", "updated_at": "2026-07-20T10:30:00.000Z",
      "price": {"card_id": "00000000-0000-4000-8000-000000000010", "status": "no_price"}
    }
    """.utf8
)
