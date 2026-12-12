import Foundation
import HTTPTypes
import KamaalAuth
import OpenAPIRuntime
import SwiftUI
import TCGCardDetails
import TCGSearchCore
import TCGSnapshotTesting
import TCGTestUtils
import TCGUtils
import TCGWishlistCore
import Testing

@testable import TCGClient
@testable import TCGSearch
@testable import TCGWishlist

@MainActor
@Suite(.serialized, .tags(.snapshotIOSOnly))
struct TCGSearchPaginationViewportTests {
    @Test
    func `Search keeps the viewport when the next page arrives`() async throws {
        let transport = SearchViewportTransport()
        let feature = TCGSearch(
            client: .default(
                transport: transport,
                credentialsKeychainKey: "viewport-search-test",
                credentialsStore: InMemoryCredentialsStore()
            ),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Pikachu"
        await model.performSearch(using: feature)
        try #require(feature.results.count == 36)

        let screen = NavigationStack { TCGSearchScreen(model: model) { _, _ in EmptyView() } }
            .environment(feature)
            .environment(\.scenePhase, .active)
        try await assertPaginationPreservesViewport(screen, gate: transport.gate) { feature.results.count == 72 }
    }

    @Test
    func `Wishlist keeps the viewport when the next page arrives`() async throws {
        let client = WishlistViewportClient()
        let wishlist = TCGWishlist(
            client: client,
            accountID: nil,
            cacheRoot: TCGWishlist.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGWishlist.self)
        )
        let model = TCGWishlistScreenModel(preferences: nil)
        await model.search(using: wishlist, currency: nil)
        try #require(model.entries.count == 36)

        let screen = NavigationStack { TCGWishlistScreen(isVisible: true, model: model) { _, _ in EmptyView() } }
            .environment(\.tcgWishlist, wishlist)
            .environment(\.scenePhase, .active)
        try await assertPaginationPreservesViewport(screen, gate: client.gate) { model.entries.count == 72 }
    }
}

private struct SearchViewportTransport: ClientTransport {
    let gate = PaginationRequestGate()

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (
        HTTPResponse, HTTPBody?
    ) {
        let isContinuation = request.path?.contains("cursor=next") == true
        if isContinuation { await gate.suspend() }
        let indices = isContinuation ? 36..<72 : 0..<36
        let cards = indices.map { index in
            [
                "id": "card-\(index)",
                "game": "pokemon",
                "name": "Pikachu",
                "card_number": String(index),
                "priced_on": "2026-07-23T00:00:00.000Z",
                "fetched_at": "2026-07-23T10:30:00.000Z",
            ]
        }
        let cursor: Any = isContinuation ? NSNull() : "next"
        let data = try JSONSerialization.data(withJSONObject: ["entries": cards, "next_cursor": cursor])
        return (HTTPResponse(status: .ok), HTTPBody(data))
    }
}

private struct WishlistViewportClient: TCGWishlistClient {
    let gate = PaginationRequestGate()

    func list(_ request: WishlistListQuery) async -> Result<WishlistPage, WishlistError> {
        let isContinuation = request.cursor != nil
        if isContinuation { await gate.suspend() }
        let indices = isContinuation ? 36..<72 : 0..<36
        let cards = indices.map { index in
            let id = String(index)
            return SearchVariantFixtures.pokemon(id, group: id, name: "Printing \(index)")
        }
        return .success(
            .init(
                entries: cards,
                nextCursor: isContinuation ? nil : "next",
                availableSetNames: [],
                availableIllustrators: [],
                availableRarities: []
            )
        )
    }

    func save(_ payload: SaveWishlistPrinting) async -> Result<Void, WishlistError> { .success(()) }

    func remove(printingKey: String) async -> Result<Void, WishlistError> { .success(()) }
}
