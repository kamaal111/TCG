//
//  TCGSearchScreenSnapshotTests.swift
//  TCGFeatures
//

import Foundation
import KamaalAuth
import SwiftUI
import TCGDesignSystem
import TCGListSupport
import TCGPreferences
import TCGSearchCore
import TCGSearchHelp
import TCGSnapshotTesting
import TCGTestUtils
import TCGUtils
import TCGWishlistCore
import Testing

@testable import TCGCardDetails
@testable import TCGClient
@testable import TCGSearch
@testable import TCGWishlist

#if os(iOS)
    import UIKit
#endif

@Suite("TCGSearch Screen Snapshot Tests", .serialized, .tags(.snapshot))
@MainActor
struct TCGSearchScreenSnapshotTests {
    @Test
    func `Renders the variant chooser before search details`() async throws {
        let group = try #require(SearchVariantFixtures.groups(count: 3).first)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            CardVariantDestination(group: group, purpose: .details) { card in
                Text(card.name)
            }
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
        }
    }

    @Test
    func `Hides the variant count for a single printing`() async throws {
        let group = try #require(SearchVariantFixtures.groups(count: 1).first)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeGroupedRow(group)
        }
    }

    @Test
    func `Renders a grouped One Piece result with four artwork tiles`() async throws {
        let group = try #require(priceRangeGroup)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeGroupedRow(group)
        }
    }

    @Test
    func `Hides the grouped headline range in search results`() async throws {
        let group = try #require(priceRangeGroup)
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = true
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeGroupedRow(group)
                .environment(\.tcgPricePrivacy, privacy)
        }
    }

    private var priceRangeGroup: CardVariantGroup? {
        let amounts = ["€4.00", "€7.25", "€2.50", "€5.00", "€6.00"]
        let variants = amounts.enumerated()
        let cards = variants.map { index, amount in
            let display = PricedCardDisplay(
                preferredCurrency: .eur,
                headline: .init(amountText: amount, currency: .eur),
                headlineText: "€2.50–€7.25",
                market: nil,
                conditionPrices: nil,
                conditionValues: nil,
                gradedPrices: nil,
                conversionUnavailable: false
            )
            return SearchVariantFixtures.pricedVariant(
                index,
                display: display,
                ownedConditionQuantities: index == 1 ? [.init(condition: .nearMint, quantity: 2)] : nil
            )
        }
        return CardVariantGroup.group(cards).first
    }

    private func makeGroupedRow(_ group: CardVariantGroup) -> some View {
        VStack {
            PricedCardRow(group: group, actions: .init(add: {}, showDetails: {}, exploreImage: {}))
            Spacer()
        }
        .padding()
        .cardImageLoader(PreviewCardImageLoader(outcome: .success))
    }

    @Test
    func `Renders the artwork chooser before zoom`() async throws {
        let group = try #require(SearchVariantFixtures.groups(count: 3).first)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            CardVariantPicker(variants: group.variants, purpose: .artwork, selectedID: group.card.id) { _ in }
                .cardImageLoader(PreviewCardImageLoader(outcome: .success))
        }
    }

    @Test
    func `Hides prices percentages and trends in search results`() async throws {
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = true
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        try await feature.search(
            .init(game: model.game, query: model.query, languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        .get()
        #expect(!feature.results.isEmpty)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(feature: feature, model: model).environment(\.tcgPricePrivacy, privacy)
        }
    }

    @Test
    func `Renders saved printings in the Wishlist list`() async {
        let model = await wishlistModel(entries: [detailCard, WishlistTestClient.luffy], query: "")
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            NavigationStack {
                TCGWishlistScreen(isVisible: false, model: model) { _, _ in EmptyView() }
            }
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
        }
    }

    @Test
    func `Hides prices in the Wishlist list`() async {
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = true
        let model = await wishlistModel(entries: [detailCard, WishlistTestClient.luffy], query: "")
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            NavigationStack {
                TCGWishlistScreen(isVisible: false, model: model) { _, _ in EmptyView() }
            }
            .environment(\.tcgPricePrivacy, privacy)
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
        }
    }

    @Test
    func `Renders the English name in saved Wishlist details`() async {
        let search = TCGSearch(
            client: .preview(hasValidCredentials: false),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let date = Date(timeIntervalSince1970: 0)
        let card = PricedCard(
            id: "wishlist-shiftry",
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: true,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .pokemon,
            name: "ダーテング",
            cardNumber: "072/071",
            setName: "Wild Force",
            rarity: nil,
            illustrator: "Mitsuhiro Arita",
            englishSearchAlias: "Shiftry",
            variantName: nil,
            imageURL: nil,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: nil,
            pricedOn: date,
            pricedOnText: "—",
            fetchedAtText: "—",
            language: nil
        )
        #expect(search.results.isEmpty)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGSearchDetailView(
                card: card,
                variants: [],
                isWishlistEntry: true,
                onWishlistRemoval: nil,
                addForm: { _, _ in EmptyView() }
            )
            .tcgSearch(search)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
        }
    }

    @Test
    func `Renders Wishlist pricing without search results`() async {
        let search = TCGSearch(
            client: .preview(hasValidCredentials: false),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        #expect(search.results.isEmpty)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGSearchDetailView(
                card: detailCard,
                variants: [],
                isWishlistEntry: true,
                onWishlistRemoval: nil,
                addForm: { _, _ in EmptyView() }
            )
            .tcgSearch(search)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
            .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
        }
    }

    @Test
    func `Renders no matching Wishlist printings`() async {
        let model = await wishlistModel(entries: [], query: "Pikachu")
        // Capture the results state independently of the system search field's clear button.
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGWishlistScreen(isVisible: false, model: model) { _, _ in EmptyView() }
        }
    }

    private func wishlistModel(entries: [PricedCard], query: String) async -> TCGWishlistScreenModel {
        let wishlist = TCGWishlist(
            client: WishlistTestClient(
                responses: [
                    .success(
                        .init(
                            entries: entries,
                            nextCursor: nil,
                            availableSetNames: [],
                            availableIllustrators: [],
                            availableRarities: []
                        )
                    )
                ],
                firstRequestGate: nil,
                saves: []
            ),
            accountID: nil,
            cacheRoot: TCGWishlist.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGWishlist.self)
        )
        let model = TCGWishlistScreenModel(preferences: nil)
        model.filterState.query = query
        await model.refresh(using: wishlist, currency: nil)
        return model
    }

    #if os(iOS)
        @Test
        func `Shows a filled Wishlist heart to the left of Add`() async {
            await assertWishlistToolbar(saved: true, testName: #function)
        }

        @Test
        func `Shows an outlined Wishlist heart to the left of Add`() async {
            await assertWishlistToolbar(saved: false, testName: #function)
        }

        private func assertWishlistToolbar(saved: Bool, testName: String) async {
            let privacy = TCGPricePrivacy(defaults: nil)
            privacy.hidePrices = true
            let card = PricedCard(
                id: "550e8400-e29b-41d4-a716-446655440000",
                printingKey: String(repeating: "a", count: 64),
                variantGroupKey: nil,
                isWishlisted: saved,
                ownedConditionQuantities: nil,
                catalogSets: nil,
                game: .onePiece,
                name: "Monkey.D.Luffy",
                cardNumber: "OP05-119",
                setName: "Awakening of the New Era",
                rarity: nil,
                illustrator: nil,
                englishSearchAlias: nil,
                variantName: "Alternate Art",
                imageURL: nil,
                marketEstimate: nil,
                conditionEstimates: nil,
                display: nil,
                pricedOn: Date(timeIntervalSince1970: 0),
                pricedOnText: "—",
                fetchedAtText: "—",
                language: nil
            )
            await assertScreenSnapshot(
                testName: testName,
                fileID: #fileID,
                file: #filePath,
                line: #line,
                column: #column
            ) {
                TCGSearchDetailView(
                    card: card,
                    variants: [],
                    isWishlistEntry: false,
                    onWishlistRemoval: nil,
                    addForm: { _, _ in EmptyView() }
                )
                .tcgSearch(
                    TCGSearch(
                        client: .preview(hasValidCredentials: false),
                        history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
                        logger: TCGLogging.logger(from: TCGSearch.self)
                    )
                )
                .environment(
                    \.tcgWishlist,
                    TCGWishlist(
                        client: WishlistTestClient(responses: [], firstRequestGate: nil, saves: []),
                        accountID: nil,
                        cacheRoot: TCGWishlist.defaultCacheRoot,
                        now: { .now },
                        logger: TCGLogging.logger(from: TCGWishlist.self)
                    )
                )
                .environment(\.tcgPricePrivacy, privacy)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background)
            }
        }
    #endif

    @Test
    func `Hides financial sections in search details`() async {
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = true
        let card = catalogConditionCard(gradedPrices: gradedPrices, ownedConditionQuantities: nil)
        #expect(card.displayConditionValues?.contains { $0.basis == .interpolated } == true)
        #expect(card.displayGradedPrices.count == 2)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGSearchDetailView(
                card: card,
                variants: [],
                isWishlistEntry: false,
                onWishlistRemoval: nil,
                addForm: { _, _ in EmptyView() }
            )
            .tcgSearch(
                TCGSearch(
                    client: .preview(hasValidCredentials: false),
                    history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
                    logger: TCGLogging.logger(from: TCGSearch.self)
                )
            )
            .environment(\.tcgPricePrivacy, privacy)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
        }
    }

    @Test
    func `Hides conversion failures in search details`() async {
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = true
        let source = detailCard
        let card = PricedCard(
            id: source.id,
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: source.game,
            name: source.name,
            cardNumber: source.cardNumber,
            setName: nil,
            rarity: nil,
            illustrator: source.illustrator,
            englishSearchAlias: source.englishSearchAlias,
            variantName: nil,
            imageURL: source.imageURL,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: .init(
                preferredCurrency: .eur,
                headline: nil,
                headlineText: nil,
                market: nil,
                conditionPrices: nil,
                conditionValues: nil,
                gradedPrices: nil,
                conversionUnavailable: true
            ),
            pricedOn: source.pricedOn,
            pricedOnText: "—",
            fetchedAtText: "—",
            language: nil
        )
        #expect(card.conversionUnavailable)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGSearchDetailView(
                card: card,
                variants: [],
                isWishlistEntry: false,
                onWishlistRemoval: nil,
                addForm: { _, _ in EmptyView() }
            )
            .tcgSearch(
                TCGSearch(
                    client: .preview(hasValidCredentials: false),
                    history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
                    logger: TCGLogging.logger(from: TCGSearch.self)
                )
            )
            .environment(\.tcgPricePrivacy, privacy)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
        }
    }

    @Test
    func `Renders illustrator search results`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.mode = .illustrator
        model.query = "Akira Egawa"
        await model.performSearch(using: feature)
        #expect(feature.results.first?.illustrator == "Akira Egawa")
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Keeps pricing rows visible while refreshing`() async {
        let lightTransport = HistoryPricingTransport(suspended: true)
        let darkTransport = HistoryPricingTransport(suspended: true)
        let light = await makeRefreshingState(transport: lightTransport)
        let dark = await makeRefreshingState(transport: darkTransport)
        var states = [light, dark]

        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            let state = states.removeFirst()
            #expect(state.feature.isSearching)
            #expect(state.feature.results.count == 1)
            return makeScreen(feature: state.feature, model: state.model)
        }

        await lightTransport.resume(count: 2)
        await darkTransport.resume(count: 2)
        await light.refresh.value
        await dark.refresh.value
    }

    private func makeRefreshingState(transport: HistoryPricingTransport) async -> (
        feature: TCGSearch, model: TCGSearchScreenModel, refresh: Task<Void, Never>
    ) {
        let feature = TCGSearch(
            client: .default(
                transport: transport,
                credentialsKeychainKey: "refresh-snapshot-credentials",
                credentialsStore: InMemoryCredentialsStore()
            ),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        let initial = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 1)
        await transport.resume(count: 1)
        await initial.value
        let refresh = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 2)
        return (feature, model, refresh)
    }

    @Test
    func `Renders pricing results`() async throws {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        model.game = .pokemon
        try await feature.search(
            .init(game: model.game, query: model.query, languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        .get()

        #if os(iOS)
            let animationsWereEnabled = UIView.areAnimationsEnabled
        #endif

        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }

        #if os(iOS)
            #expect(UIView.areAnimationsEnabled == animationsWereEnabled)
        #endif
    }

    @Test
    func `Renders multiple selected search sets`() async {
        let state = await makeSetFilteredState(setNames: ["Crown Zenith", "Lost Origin"], nextOutcome: .matches)
        #expect(state.model.filteredResults(using: state.feature).count == 3)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: state.feature, model: state.model) }
    }

    @Test
    func `Renders no matching search sets after refresh`() async {
        let state = await makeSetFilteredState(setNames: ["Crown Zenith"], nextOutcome: .matches)
        await state.model.performSearch(using: state.feature)
        #expect(state.model.filteredResults(using: state.feature).isEmpty)
        #expect(state.feature.results.count == 1)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: state.feature, model: state.model) }
    }

    @Test
    func `Shows the empty filtered state while a continuation is available`() async {
        let state = await makeSetFilteredState(setNames: ["Crown Zenith"], nextOutcome: .firstPage)
        await state.model.performSearch(using: state.feature)
        #expect(state.model.filteredResults(using: state.feature).isEmpty)
        #expect(state.feature.nextCursor == "continue-search")
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(feature: state.feature, model: state.model)
                .environment(\.scenePhase, .inactive)
        }
    }

    #if os(iOS)
        @Test
        func `Renders selected search sets with large text`() async {
            let state = await makeSetFilteredState(setNames: ["Crown Zenith", "Lost Origin"], nextOutcome: .matches)
            #expect(state.model.setNames.count == 2)
            await assertScreenSnapshot(
                testName: #function,
                fileID: #fileID,
                file: #filePath,
                line: #line,
                column: #column
            ) {
                makeScreen(feature: state.feature, model: state.model)
                    .environment(\.dynamicTypeSize, .accessibility3)
            }
        }
    #endif

    private func makeSetFilteredState(
        setNames: Set<String>,
        nextOutcome: HistoryPricingTransport.Outcome
    ) async -> (
        feature: TCGSearch, model: TCGSearchScreenModel
    ) {
        let transport = HistoryPricingTransport(suspended: false)
        await transport.setOutcome(.sets, for: 1)
        await transport.setOutcome(nextOutcome, for: 2)
        let feature = TCGSearch(
            client: .default(
                transport: transport,
                credentialsKeychainKey: "set-filter-snapshot-credentials",
                credentialsStore: InMemoryCredentialsStore()
            ),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        await model.performSearch(using: feature)
        model.setNames = setNames
        return (feature, model)
    }

    @Test
    func `Renders an empty search`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .empty),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )

        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                feature: feature,
                model: TCGSearchScreenModel(
                    preferences: nil,
                    debounce: CardQueryConfiguration.queryDebounce,
                    gameSelection: .init(preferences: nil)
                )
            )
        }
    }

    @Test
    func `Renders an empty One Piece search`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .empty),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.game = .onePiece

        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Renders no results guidance`() async throws {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .noResults),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Missing card"
        try await feature.search(
            .init(game: model.game, query: model.query, languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        .get()

        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Renders One Piece no results guidance`() async throws {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .noResults),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.game = .onePiece
        model.query = "OP99-999"
        try await feature.search(
            .init(game: model.game, query: model.query, languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        .get()

        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Renders a Japanese language filter`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .empty),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.languages = [.japanese]

        #expect(model.languages == [.japanese])
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Explains Pokemon names and set numbers`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeHelp(game: .pokemon) }
    }

    @Test
    func `Explains One Piece names and card numbers`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeHelp(game: .onePiece) }
    }

    @Test
    func `Renders complete card details`() async {
        let card = catalogConditionCard(
            gradedPrices: nil,
            ownedConditionQuantities: [
                .init(condition: .nearMint, quantity: 2),
                .init(condition: .excellent, quantity: 1),
            ]
        )
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGSearchDetailView(
                card: card,
                variants: [],
                isWishlistEntry: false,
                onWishlistRemoval: nil,
                addForm: { _, _ in EmptyView() }
            )
            .tcgSearch(
                TCGSearch(
                    client: .preview(hasValidCredentials: false),
                    history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
                    logger: TCGLogging.logger(from: TCGSearch.self)
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
            .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
        }
    }

    @Test
    func `Renders card details without pricing or artwork`() async {
        let card = PricedCard(
            id: "missing-price",
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .onePiece,
            name: "Nami",
            cardNumber: "OP01-016",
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
                conditionValues: nil,
                gradedPrices: nil,
                conversionUnavailable: false
            ),
            pricedOn: Date(timeIntervalSince1970: 1_750_000_000),
            pricedOnText: "Jun 15, 2025",
            fetchedAtText: "Jun 15, 2025 at 3:06 PM",
            language: nil
        )
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGSearchDetailView(
                card: card,
                variants: [],
                isWishlistEntry: false,
                onWishlistRemoval: nil,
                addForm: { _, _ in EmptyView() }
            )
            .tcgSearch(
                TCGSearch(
                    client: .preview(hasValidCredentials: false),
                    history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
                    logger: TCGLogging.logger(from: TCGSearch.self)
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
            .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
        }
    }

    @Test
    func `Renders fitted image exploration`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            CardImageExplorer(url: detailCard.imageURL)
                .cardImageLoader(PreviewCardImageLoader(outcome: .success))
        }
    }

    @Test
    func `Renders failed image exploration with retry`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            CardImageExplorer(url: detailCard.imageURL)
                .cardImageLoader(PreviewCardImageLoader(outcome: .failure))
        }
    }

    @Test
    func `Renders image exploration while loading`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            CardImageExplorer(url: detailCard.imageURL)
                .cardImageLoader(SuspendedImageLoader())
        }
    }

    private var detailCard: PricedCard {
        PricedCard(
            id: "details",
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .pokemon,
            name: "Giratina V",
            cardNumber: "186/196",
            setName: nil,
            rarity: "Special Art Rare",
            illustrator: "Shinji Kanda",
            englishSearchAlias: nil,
            variantName: nil,
            imageURL: URL(string: "https://images.example.com/giratina.png")!,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: .init(
                preferredCurrency: .usd,
                headline: .init(amountText: "$420.00", currency: .usd),
                headlineText: nil,
                market: .init(
                    condition: .nearMint,
                    currency: .usd,
                    lowText: "$420.00",
                    marketText: "$450.00",
                    trend7d: .init(priceChangeText: "$12.00", percentChange: 2.7, trend: .up),
                    trend30d: .init(priceChangeText: "-$20.00", percentChange: -4.3, trend: .down)
                ),
                conditionPrices: nil,
                conditionValues: nil,
                gradedPrices: nil,
                conversionUnavailable: false
            ),
            pricedOn: Date(timeIntervalSince1970: 1_750_000_000),
            pricedOnText: "Jun 15, 2025",
            fetchedAtText: "Jun 15, 2025 at 3:06 PM",
            language: nil
        )
    }

    @Test
    func `Renders condition quotes in Wishlist details`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGSearchDetailView(
                card: catalogConditionCard(gradedPrices: nil, ownedConditionQuantities: nil),
                variants: [],
                isWishlistEntry: true,
                onWishlistRemoval: nil,
                addForm: { _, _ in EmptyView() }
            )
            .tcgSearch(
                TCGSearch(
                    client: .preview(hasValidCredentials: false),
                    history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
                    logger: TCGLogging.logger(from: TCGSearch.self)
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
            .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
        }
    }

    @Test
    func `Renders graded-only search details`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeGradedDetail(isWishlistEntry: false)
        }
    }

    @Test
    func `Renders graded-only Wishlist details`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeGradedDetail(isWishlistEntry: true)
        }
    }

    private var gradedPrices: [GradedPrice] {
        [
            .init(company: "BGS", grade: 9.5, currency: .usd, lowText: nil, marketText: "$90.00", population: nil),
            .init(company: "PSA", grade: 10, currency: .usd, lowText: "$80.00", marketText: "$100.00", population: 125),
        ]
    }

    private func makeGradedDetail(isWishlistEntry: Bool) -> some View {
        let pricedOn = Date(timeIntervalSince1970: 1_750_000_000)
        let card = PricedCard(
            id: "graded-only",
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .pokemon,
            name: "Giratina V",
            cardNumber: "186/196",
            setName: nil,
            rarity: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            variantName: nil,
            imageURL: nil,
            marketEstimate: nil,
            conditionEstimates: [],
            display: .init(
                preferredCurrency: .usd,
                headline: nil,
                headlineText: nil,
                market: nil,
                conditionPrices: [],
                conditionValues: [],
                gradedPrices: gradedPrices,
                conversionUnavailable: false
            ),
            pricedOn: pricedOn,
            pricedOnText: "Jun 15, 2025",
            fetchedAtText: "Jun 15, 2025 at 3:06 PM",
            language: nil
        )
        return TCGSearchDetailView(
            card: card,
            variants: [],
            isWishlistEntry: isWishlistEntry,
            onWishlistRemoval: nil,
            addForm: { _, _ in EmptyView() }
        )
        .tcgSearch(
            TCGSearch(
                client: .preview(hasValidCredentials: false),
                history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
                logger: TCGLogging.logger(from: TCGSearch.self)
            )
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
    }

    private func catalogConditionCard(
        gradedPrices: [GradedPrice]?,
        ownedConditionQuantities: [CardConditionQuantity]?
    ) -> PricedCard {
        PricedCard(
            id: "catalog-condition-prices",
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: ownedConditionQuantities,
            catalogSets: nil,
            game: .pokemon,
            name: "Giratina V",
            cardNumber: "186/196",
            setName: nil,
            rarity: detailCard.rarity,
            illustrator: "Shinji Kanda",
            englishSearchAlias: nil,
            variantName: nil,
            imageURL: detailCard.imageURL,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: .init(
                preferredCurrency: .usd,
                headline: nil,
                headlineText: nil,
                market: nil,
                conditionPrices: [
                    MarketPrice(
                        condition: .nearMint,
                        currency: .usd,
                        lowText: "$18.00",
                        marketText: "$20.00",
                        trend7d: nil,
                        trend30d: nil
                    ),
                    MarketPrice(
                        condition: .excellent,
                        currency: .usd,
                        lowText: "$0.02",
                        marketText: "$0.02",
                        trend7d: nil,
                        trend30d: nil
                    ),
                    MarketPrice(
                        condition: .played,
                        currency: .usd,
                        lowText: nil,
                        marketText: "$0.01",
                        trend7d: PriceMovement(priceChangeText: "$0.00", percentChange: 25, trend: .up),
                        trend30d: nil
                    ),
                ],
                conditionValues: [
                    ConditionValue(
                        condition: .mint,
                        currency: .usd,
                        amountText: "$22.22",
                        basis: .adjusted,
                        conversionUnavailable: nil
                    ),
                    ConditionValue(
                        condition: .good,
                        currency: .usd,
                        amountText: "$0.02",
                        basis: .interpolated,
                        conversionUnavailable: nil
                    ),
                ],
                gradedPrices: gradedPrices,
                conversionUnavailable: false
            ),
            pricedOn: Date(timeIntervalSince1970: 1_750_000_000),
            pricedOnText: "Jun 15, 2025",
            fetchedAtText: "Jun 15, 2025 at 3:06 PM",
            language: nil
        )
    }

    private func makeHelp(game: ClientCardGame) -> some View {
        TCGCollectionSearchHelp { TCGSearchHelpView(.cardSearch(game: game, mode: .card)) }
    }

    @Test
    func `Renders recent searches`() async {
        let feature = makeHistoryFeature()
        #expect(feature.history.entries(for: .pokemon).count == 6)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                feature: feature,
                model: TCGSearchScreenModel(
                    preferences: nil,
                    debounce: CardQueryConfiguration.queryDebounce,
                    gameSelection: .pokemonForSearchTests()
                )
            )
        }
    }

    @Test
    func `Renders matching history suggestions`() async throws {
        let feature = makeHistoryFeature()
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Gira"
        model.isSearchFocused = true
        try await feature.search(
            .init(game: .pokemon, query: model.query, languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        .get()
        #expect(feature.history.suggestions(for: model.query, game: model.game, mode: .card).count == 2)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeScreen(feature: feature, model: model) }
    }

    @Test
    func `Renders full search history`() async {
        let feature = makeHistoryFeature()
        #expect(feature.history.entries(for: .pokemon).count == 6)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeHistoryScreen(feature: feature) }
    }

    @Test
    func `Renders empty search history`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .empty),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        #expect(feature.history.entries.isEmpty)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { makeHistoryScreen(feature: feature) }
    }

    @Test
    func `Renders recent searches with large text`() async {
        let feature = makeHistoryFeature()
        #expect(feature.history.entries(for: .pokemon).count == 6)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            makeScreen(
                feature: feature,
                model: TCGSearchScreenModel(
                    preferences: nil,
                    debounce: CardQueryConfiguration.queryDebounce,
                    gameSelection: .pokemonForSearchTests()
                )
            )
            .environment(\.dynamicTypeSize, .accessibility3)
        }
    }

    private func makeHistoryFeature() -> TCGSearch {
        let history = TCGSearchHistoryStore(defaults: nil, now: { Date(timeIntervalSince1970: 1_753_267_800) })
        for query in ["sv5m 072/071", "Charizard ex 199", "Pikachu", "Giratina VSTAR GG69", "Giratina", "Eevee"] {
            history.record(query: query, game: .pokemon, mode: .card)
        }
        history.record(query: "Nami OP01-016", game: .onePiece, mode: .card)
        return TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: history,
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
    }

    private func makeHistoryScreen(feature: TCGSearch) -> some View {
        NavigationStack {
            TCGSearchHistoryScreen(
                history: feature.history,
                game: .pokemon,
                onSelect: { _ in },
                onRemove: feature.history.remove,
                onClear: { feature.history.clear(game: .pokemon) }
            )
        }
    }

    private func makeScreen(feature: TCGSearch, model: TCGSearchScreenModel) -> some View {
        #if os(iOS)
            #expect(!UIView.areAnimationsEnabled)
        #endif

        return NavigationStack { TCGSearchScreen(model: model) { _, _ in EmptyView() } }
            .environment(feature)
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
    }
}

private struct SuspendedImageLoader: CardImageLoader {
    func cachedImage(for url: URL) -> Image? { nil }

    func image(for url: URL) async -> Image? {
        do {
            try await Task.sleep(for: .seconds(60))
        } catch {}
        return nil
    }
}
