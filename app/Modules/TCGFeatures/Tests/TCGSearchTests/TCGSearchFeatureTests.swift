//
//  TCGSearchFeatureTests.swift
//  TCGFeatures
//

import Foundation
import HTTPTypes
import KamaalAuth
import KamaalLogger
import OpenAPIRuntime
import TCGPreferences
import TCGSearchCore
import TCGUtils
import Testing

@testable import TCGCardDetails
@testable import TCGClient
@testable import TCGSearch

@Suite("TCGSearch Feature Tests")
@MainActor
struct TCGSearchFeatureTests {
    @Test
    func `Changing currency ignores an older search response`() async throws {
        let transport = HistoryPricingTransport(suspended: true)
        await transport.setOutcome(.updated, for: 2)
        let client = TCGClient.default(
            transport: transport,
            credentialsKeychainKey: "currency-search",
            credentialsStore: InMemoryCredentialsStore()
        )
        let feature = TCGSearch(
            client: client,
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let preferences = TCGPreferences(
            client: .preview(hasValidCredentials: false),
            defaults: nil,
            logger: TCGLogging.logger(from: TCGPreferences.self)
        )
        await feature.refreshDisplayPrices(for: preferences.displayIdentity)
        let original = Task {
            await feature.search(
                .init(game: .pokemon, query: "Giratina", languages: [], mode: .card, cursor: nil, rarity: nil)
            )
        }
        await transport.waitUntilStarted(count: 1)
        #expect(await preferences.save(.eur))
        let refresh = Task { await feature.refreshDisplayPrices(for: preferences.displayIdentity) }
        await transport.waitUntilStarted(count: 2)
        #expect(feature.results.isEmpty)
        await transport.resume(count: 2)
        await refresh.value
        #expect(feature.results.first?.displayHeadline?.amountText == "€20.00")
        await transport.resume(count: 1)
        try await original.value.get()
        #expect(feature.results.first?.displayHeadline?.amountText == "€20.00")
        #expect(feature.displayRefreshError == nil)
    }

    @Test
    func `A failed currency refresh leaves no old search prices`() async throws {
        let transport = HistoryPricingTransport(suspended: false)
        await transport.setOutcome(.unavailable, for: 2)
        let client = TCGClient.default(
            transport: transport,
            credentialsKeychainKey: "failed-currency-search",
            credentialsStore: InMemoryCredentialsStore()
        )
        let feature = TCGSearch(
            client: client,
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let preferences = TCGPreferences(
            client: .preview(hasValidCredentials: false),
            defaults: nil,
            logger: TCGLogging.logger(from: TCGPreferences.self)
        )
        await feature.refreshDisplayPrices(for: preferences.displayIdentity)
        try await feature.search(
            .init(game: .pokemon, query: "Giratina", languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        .get()
        #expect(!feature.results.isEmpty)
        #expect(await preferences.save(.eur))
        await feature.refreshDisplayPrices(for: preferences.displayIdentity)
        #expect(feature.results.isEmpty)
        #expect(feature.displayRefreshError == .serverUnavailable)
    }

    @Test
    func `Currency refresh updates the grouped range and each variant keeps its own price`() async throws {
        let transport = HistoryPricingTransport(suspended: false)
        await transport.setOutcome(.groupedUSD, for: 1)
        await transport.setOutcome(.groupedEUR, for: 2)
        let client = TCGClient.default(
            transport: transport,
            credentialsKeychainKey: "grouped-currency-search",
            credentialsStore: InMemoryCredentialsStore()
        )
        let feature = TCGSearch(
            client: client,
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let preferences = TCGPreferences(
            client: .preview(hasValidCredentials: false),
            defaults: nil,
            logger: TCGLogging.logger(from: TCGPreferences.self)
        )
        await feature.refreshDisplayPrices(for: preferences.displayIdentity)
        try await feature.search(
            .init(game: .onePiece, query: "OP01-025", languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        .get()
        let originalGroup = try #require(CardVariantGroup.group(feature.results).first)
        #expect(originalGroup.card.display?.preferredCurrency == .usd)
        #expect(originalGroup.card.display?.headlineText == "$5.00–$10.00")

        #expect(await preferences.save(.eur))
        await feature.refreshDisplayPrices(for: preferences.displayIdentity)
        let group = try #require(CardVariantGroup.group(feature.results).first)
        #expect(group.card.display?.preferredCurrency == .eur)
        #expect(group.card.display?.headlineText == "€4.00–€8.00")

        let first = try #require(group.variants.first)
        let last = try #require(group.variants.last)
        #expect(group.destinationCard(selected: first)?.displayHeadline?.amountText == "€4.00")
        #expect(group.destinationCard(selected: last)?.displayHeadline?.amountText == "€8.00")
    }

    @Test
    func `Completed search identity is normalized retained on cancellation and reset on clearing`() async throws {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        try await feature.search(
            .init(
                game: .pokemon,
                query: "  Giratina  ",
                languages: [.english, .japanese],
                mode: .card,
                cursor: nil,
                rarity: nil
            )
        )
        .get()
        let identity = TCGSearch.SearchIdentity(
            .init(game: .pokemon, query: "Giratina", languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        #expect(feature.completedSearch == identity)
        feature.cancel()
        #expect(feature.completedSearch == identity)
        #expect(feature.hasSearched)
        feature.clear()
        #expect(feature.completedSearch == nil)
        #expect(!feature.hasSearched)
        #expect(feature.results.isEmpty)
    }

    @Test
    func `Next page ignores duplicate triggers and appends unseen cards in order`() async throws {
        let transport = HistoryPricingTransport(suspended: true)
        await transport.setOutcome(.firstPage, for: 1)
        await transport.setOutcome(.sets, for: 2)
        let feature = makePaginationFeature(transport)
        let first = Task {
            await feature.search(
                .init(game: .pokemon, query: "Giratina", languages: [], mode: .card, cursor: nil, rarity: nil)
            )
        }
        await transport.waitUntilStarted(count: 1)
        await transport.resume(count: 1)
        try await first.value.get()
        let cursor = try #require(feature.nextCursor)

        let next = Task { await feature.loadNextPage(cursor, retry: false) }
        await transport.waitUntilStarted(count: 2)
        #expect(feature.isLoadingNextPage)
        await feature.loadNextPage(cursor, retry: false)
        #expect(await transport.requestCount == 2)
        await transport.resume(count: 2)
        await next.value

        #expect(feature.results.map(\.id) == ["zenith", "origin", "zenith-2", "unknown"])
        #expect(feature.nextCursor == nil)
        #expect(!feature.isLoadingNextPage)
        await feature.loadNextPage(cursor, retry: false)
        #expect(await transport.requestCount == 2)
    }

    @Test
    func `Collection changes refresh ownership without losing loaded pages or adding history`() async throws {
        let transport = HistoryPricingTransport(suspended: true)
        await transport.setOutcome(.firstPage, for: 1)
        await transport.setOutcome(.sets, for: 2)
        await transport.setOutcome(.ownedFirstPage, for: 3)
        await transport.setOutcome(.sets, for: 4)
        let feature = makePaginationFeature(transport)
        let first = Task {
            await feature.search(
                .init(game: .pokemon, query: "Giratina", languages: [], mode: .card, cursor: nil, rarity: nil)
            )
        }
        await transport.waitUntilStarted(count: 1)
        await transport.resume(count: 1)
        try await first.value.get()
        let cursor = try #require(feature.nextCursor)
        let next = Task { await feature.loadNextPage(cursor, retry: false) }
        await transport.waitUntilStarted(count: 2)
        await transport.resume(count: 2)
        await next.value
        let originalIDs = feature.results.map(\.id)

        let refresh = Task { await feature.refreshCollectionOwnership(for: 1) }
        await transport.waitUntilStarted(count: 3)
        await transport.resume(count: 3)
        await transport.waitUntilStarted(count: 4)
        #expect(feature.results.map(\.id) == originalIDs)
        #expect(feature.results.first?.ownedConditionQuantities == [])
        #expect(feature.nextScrollPage == nil)
        await transport.resume(count: 4)
        await refresh.value
        #expect(feature.results.map(\.id) == originalIDs)
        #expect(feature.results.first?.ownedConditionQuantities == [.init(condition: .nearMint, quantity: 2)])
        #expect(feature.history.entries(for: .pokemon).isEmpty)
        #expect(feature.displayRefreshError == nil)
    }

    @Test
    func `Search rereads ownership when the collection changes during a request`() async throws {
        let transport = HistoryPricingTransport(suspended: true)
        await transport.setOutcome(.firstPage, for: 1)
        await transport.setOutcome(.ownedFirstPage, for: 2)
        let feature = makePaginationFeature(transport)
        await feature.refreshCollectionOwnership(for: 0)

        let search = Task {
            await feature.search(
                .init(game: .pokemon, query: "Giratina", languages: [], mode: .card, cursor: nil, rarity: nil)
            )
        }
        await transport.waitUntilStarted(count: 1)
        await feature.refreshCollectionOwnership(for: 1)
        await transport.resume(count: 1)
        await transport.waitUntilStarted(count: 2)
        #expect(feature.results.isEmpty)
        await transport.resume(count: 2)
        try await search.value.get()

        #expect(feature.results.first?.ownedConditionQuantities == [.init(condition: .nearMint, quantity: 2)])
        #expect(await transport.requestCount == 2)
    }

    @Test
    func `Retry keeps the language and rarity filters with the same cursor`() async throws {
        let transport = HistoryPricingTransport(suspended: false)
        await transport.setOutcome(.firstPage, for: 1)
        await transport.setOutcome(.unavailable, for: 2)
        let feature = makePaginationFeature(transport)
        try await feature.search(
            .init(
                game: .pokemon,
                query: "Giratina",
                languages: [.japanese],
                mode: .card,
                cursor: nil,
                rarity: .init(labels: ["Secret Rare"])
            )
        )
        .get()
        let cursor = try #require(feature.nextCursor)

        await feature.loadNextPage(cursor, retry: false)
        #expect(feature.didFailToLoadNextPage)
        #expect(feature.results.map(\.id) == ["zenith"])
        await feature.loadNextPage(cursor, retry: false)
        #expect(await transport.requestCount == 2)
        await feature.loadNextPage(cursor, retry: true)

        let continuationPath =
            "/app-api/pricing/search?search_by=card&languages=ja&rarity=Secret%20Rare&cursor=continue-search&game=pokemon&query=Giratina"
        let paths = await transport.paths
        #expect(Array(paths.dropFirst()) == [continuationPath, continuationPath])
        #expect(feature.results.map(\.id) == ["zenith", "giratina"])
        #expect(!feature.didFailToLoadNextPage)
    }

    @Test
    func `Changing search discards a delayed continuation response`() async throws {
        let transport = HistoryPricingTransport(suspended: true)
        await transport.setOutcome(.firstPage, for: 1)
        await transport.setOutcome(.sets, for: 2)
        await transport.setOutcome(.empty, for: 3)
        let feature = makePaginationFeature(transport)
        let first = Task {
            await feature.search(
                .init(game: .pokemon, query: "Giratina", languages: [], mode: .card, cursor: nil, rarity: nil)
            )
        }
        await transport.waitUntilStarted(count: 1)
        await transport.resume(count: 1)
        try await first.value.get()
        let cursor = try #require(feature.nextCursor)
        let next = Task { await feature.loadNextPage(cursor, retry: false) }
        await transport.waitUntilStarted(count: 2)

        let replacement = Task {
            await feature.search(
                .init(game: .pokemon, query: "Pikachu", languages: [], mode: .card, cursor: nil, rarity: nil)
            )
        }
        await transport.waitUntilStarted(count: 3)
        await transport.resume(count: 3)
        try await replacement.value.get()
        await transport.resume(count: 2)
        await next.value

        #expect(feature.completedSearch?.query == "Pikachu")
        #expect(feature.results.isEmpty)
        #expect(feature.nextCursor == nil)
        #expect(!feature.isLoadingNextPage)
    }

    private func makePaginationFeature(_ transport: HistoryPricingTransport) -> TCGSearch {
        TCGSearch(
            client: .default(
                transport: transport,
                credentialsKeychainKey: "pagination-search",
                credentialsStore: InMemoryCredentialsStore()
            ),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
    }

    @Test
    func `Search populates matching priced cards`() async throws {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )

        try await feature.search(
            .init(game: .pokemon, query: "Giratina", languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        .get()

        #expect(feature.hasSearched)
        #expect(feature.results == [PreviewTCGPricingClient.samplePricedCards[1]])
    }

    @Test
    func `No results clears matches and records that a search happened`() async throws {
        let holder = LogHolder(max: 8)
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .noResults),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: KamaalLogger(from: TCGSearch.self, holder: holder)
        )

        try await feature.search(
            .init(game: .onePiece, query: "Missing", languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        .get()

        #expect(feature.hasSearched)
        #expect(feature.results.isEmpty)
        let logs = await holder.logs.filter { $0.message.hasPrefix("pricing.") }
        #expect(logs.map(\.message) == ["pricing.search.started", "pricing.search.completed"])
        let started = try #require(logs.first)
        let completed = try #require(logs.last)
        let attempt = try #require(started.fields().first { $0.name == "attempt_id" })
        #expect(completed.fields().contains(attempt))
        #expect(completed.fields().contains(.init("game", ClientCardGame.onePiece.rawValue, privacy: .public)))
        #expect(completed.fields().first { $0.name == "result_count" }?.value.displayText == "0")
        #expect(
            logs.allSatisfy {
                !$0.fields(includingPrivate: true).contains { $0.value.displayText.contains("Missing") }
            }
        )
    }

    @Test
    func `Server unavailable maps to a feature error`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .serverUnavailable),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )

        await #expect(throws: TCGSearchOperationError.serverUnavailable) {
            try await feature.search(
                .init(game: .pokemon, query: "Giratina", languages: [], mode: .card, cursor: nil, rarity: nil)
            )
            .get()
        }
    }

    @Test
    func `A changed language supersedes a delayed search failure`() async throws {
        let transport = LanguagePricingTransport()
        let client = TCGClient.default(
            transport: transport,
            credentialsKeychainKey: "language-pricing-test-credentials",
            credentialsStore: InMemoryCredentialsStore()
        )
        let feature = TCGSearch(
            client: client,
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let first = Task {
            await feature.search(
                .init(game: .pokemon, query: "Shiftry", languages: [.japanese], mode: .card, cursor: nil, rarity: nil)
            )
        }
        await transport.waitUntilStarted()
        try await feature.search(
            .init(game: .pokemon, query: "Shiftry", languages: [.english], mode: .card, cursor: nil, rarity: nil)
        )
        .get()
        await transport.releaseFirstSearch()
        try await first.value.get()

        #expect(feature.hasSearched)
        #expect(!feature.isSearching)
        #expect(feature.results.isEmpty)
        #expect(
            feature.completedSearch
                == TCGSearch.SearchIdentity(
                    .init(
                        game: .pokemon,
                        query: "Shiftry",
                        languages: [.english],
                        mode: .card,
                        cursor: nil,
                        rarity: nil
                    )
                )
        )
        #expect(
            await transport.paths == [
                "/app-api/pricing/search?search_by=card&languages=ja&game=pokemon&query=Shiftry",
                "/app-api/pricing/search?search_by=card&languages=en&game=pokemon&query=Shiftry",
            ]
        )
    }

    @Test
    func `Cancelling a superseded search does not report a failure`() async throws {
        let transport = SuspendedPricingTransport()
        let client = TCGClient.default(
            transport: transport,
            credentialsKeychainKey: "cancelled-pricing-test-credentials",
            credentialsStore: InMemoryCredentialsStore()
        )
        let feature = TCGSearch(
            client: client,
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let task = Task {
            await feature.search(
                .init(game: .pokemon, query: "Pikachu", languages: [], mode: .card, cursor: nil, rarity: nil)
            )
        }
        await transport.waitUntilStarted()

        task.cancel()
        try await task.value.get()

        #expect(!feature.isSearching)
        #expect(!feature.hasSearched)
        #expect(feature.results.isEmpty)
    }
}

private actor SuspendedPricingTransport: ClientTransport {
    private var hasStarted = false
    private var startedContinuation: CheckedContinuation<Void, Never>?

    func waitUntilStarted() async {
        if hasStarted { return }
        await withCheckedContinuation { startedContinuation = $0 }
    }

    func send(
        _: HTTPRequest,
        body _: HTTPBody?,
        baseURL _: URL,
        operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        hasStarted = true
        startedContinuation?.resume()
        startedContinuation = nil
        try await Task.sleep(for: .seconds(60))
        throw CancellationError()
    }
}

private actor LanguagePricingTransport: ClientTransport {
    private(set) var paths: [String] = []
    private var startedContinuation: CheckedContinuation<Void, Never>?
    private var firstSearchContinuation: CheckedContinuation<Void, Never>?

    func waitUntilStarted() async {
        if !paths.isEmpty { return }
        await withCheckedContinuation { startedContinuation = $0 }
    }

    func releaseFirstSearch() {
        firstSearchContinuation?.resume()
        firstSearchContinuation = nil
    }

    func send(
        _ request: HTTPRequest,
        body _: HTTPBody?,
        baseURL _: URL,
        operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        paths.append(request.path ?? "")
        if paths.count == 1 {
            await withCheckedContinuation { continuation in
                firstSearchContinuation = continuation
                startedContinuation?.resume()
                startedContinuation = nil
            }
            return (HTTPResponse(status: .serviceUnavailable), nil)
        }
        return (
            HTTPResponse(status: .ok),
            HTTPBody(
                Data(
                    """
                    {"entries": [], "next_cursor": null}
                    """.utf8
                )
            )
        )
    }
}
