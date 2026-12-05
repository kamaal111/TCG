import Foundation
import HTTPTypes
import OpenAPIRuntime
import SwiftUI
import TCGSnapshotTesting
import TCGTestUtils
import Testing

@testable import TCGCards
@testable import TCGClient

@MainActor
@Suite(.serialized, .tags(.snapshotIOSOnly))
struct TCGCardsPaginationViewportTests {
    @Test
    func `Collections keeps the viewport when the next page arrives`() async throws {
        let transport = CardsViewportTransport()
        let cards = try CSVImportTestClient.makeCollection(transport: transport)
        let model = TCGCardsListScreenModel(preferences: nil)
        await model.load(using: cards)
        try #require(cards.cards.count == 36)

        let screen = NavigationStack { TCGCardsListScreen(model: model, hidesScrollBackground: false) }
            .environment(cards)
        try await assertPaginationPreservesViewport(screen, gate: transport.gate) { cards.cards.count == 72 }
    }

    @Test
    func `Binder card choices keep the viewport when the next page arrives`() async throws {
        let transport = CardsViewportTransport()
        let cards = try CSVImportTestClient.makeCollection(transport: transport)
        let context = await CollectionTestFixtures.loadedContext()
        let model = BinderSlotEditorModel(
            collection: CollectionTestFixtures.binder(columns: 3, rows: 3),
            position: .init(pageID: CollectionTestFixtures.emptyPage.id, row: 1, column: 1),
            card: nil
        )
        await model.load(using: cards, collections: context.collections)
        try #require(model.availableCards.count == 36)

        let screen = NavigationStack { BinderSlotEditor(model: model, collections: context.collections, onSaved: {}) }
            .environment(cards)
        try await assertPaginationPreservesViewport(screen, gate: transport.gate) { model.availableCards.count == 72 }
    }
}

private struct CardsViewportTransport: ClientTransport {
    let gate = PaginationRequestGate()

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (
        HTTPResponse, HTTPBody?
    ) {
        if request.path == "/app-api/cards/prices" {
            return (HTTPResponse(status: .ok), HTTPBody(#"{"prices":[]}"#))
        }
        guard request.path?.hasPrefix("/app-api/cards") == true, request.method == .get else {
            return (HTTPResponse(status: .notFound), HTTPBody("{}"))
        }
        let continuation = request.path?.contains("cursor=next") == true
        if continuation { await gate.suspend() }
        let indices = continuation ? 36..<72 : 0..<36
        let cards = indices.map { index -> [String: Any] in
            [
                "id": UUID().uuidString.lowercased(),
                "game": "pokemon",
                "name": "Pikachu \(index)",
                "set_name": "Base Set",
                "card_number": String(index),
                "notes": NSNull(),
                "purchases": [],
                "purchase_price_change_percent": NSNull(),
                "created_at": "2026-07-20T10:30:00.000Z",
                "updated_at": "2026-07-20T10:30:00.000Z",
            ]
        }
        let cursor: Any = continuation ? NSNull() : "next"
        let data = try JSONSerialization.data(
            withJSONObject: [
                "entries": cards,
                "next_cursor": cursor,
                "available_set_names": [],
                "available_illustrators": [],
            ]
        )
        return (HTTPResponse(status: .ok), HTTPBody(data))
    }
}
