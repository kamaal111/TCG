import Foundation
import HTTPTypes
import KamaalAuth
import OpenAPIRuntime
import TCGCardDetails
import TCGListSupport
import TCGSearchCore
import TCGUtils
import Testing

@testable import TCGClient
@testable import TCGSearch

@Suite("TCGSearch Screen Model Tests")
@MainActor
struct TCGSearchScreenModelTests {
    @Test
    func `Shares the saved game selection with Sets`() throws {
        let name = "TCGSearchScreenModelTests.SharedGame.\(UUID())"
        let preferences = try #require(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }

        let selection = TCGGameSelection(preferences: preferences)
        #expect(selection.game == .pokemon)
        #expect(selection.searchGame == nil)
        selection.game = .onePiece
        let model = TCGSearchScreenModel(preferences: preferences, debounce: .zero, gameSelection: selection)
        #expect(model.game == .onePiece)
        model.game = .pokemon
        #expect(selection.game == .pokemon)
        #expect(TCGGameSelection(preferences: preferences).game == .pokemon)
    }

    @Test
    func `Clearing a legacy One Piece selection preserves the Sets game across launches`() throws {
        let name = "TCGSearchScreenModelTests.SharedGame.\(UUID())"
        let preferences = try #require(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }
        preferences.set("one_piece", forKey: "TCGSearch.game")

        let selection = TCGGameSelection(preferences: preferences)
        #expect(selection.searchGame == .onePiece)
        selection.searchGame = nil

        let restored = TCGGameSelection(preferences: preferences)
        #expect(restored.searchGame == nil)
        #expect(restored.game == .onePiece)
        restored.game = .onePiece
        #expect(restored.searchGame == .onePiece)
    }

    @Test(arguments: [1, 2, 3, 4, 5])
    func `Collage uses one two or four unique artworks`(count: Int) throws {
        let group = try #require(SearchVariantFixtures.groups(count: count).first)
        let expected = count >= 4 ? 4 : min(count, 2)
        #expect(group.collageURLs.count == expected)
        #expect(group.variants.count == count)
    }

    @Test
    func `Missing and repeated artwork does not reduce the variant count`() throws {
        let cards = [
            SearchVariantFixtures.variant(0, image: nil, hasArtwork: false, price: nil),
            SearchVariantFixtures.variant(1, image: nil, hasArtwork: true, price: nil),
            SearchVariantFixtures.variant(2, image: 1, hasArtwork: true, price: nil),
        ]
        let group = try #require(CardVariantGroup.group(cards).first)
        let imageURL = try #require(cards[1].imageURL)
        #expect(group.collageURLs == [imageURL])
        #expect(group.variants.count == 3)
    }

    @Test
    func `Groups One Piece variants across pages without grouping Pokémon by number`() throws {
        let base = PricedCard(
            id: "zoro-foil",
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .onePiece,
            name: "Roronoa Zoro",
            cardNumber: "OP01-025",
            setName: nil,
            rarity: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            variantName: "foil",
            imageURL: nil,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: nil,
            pricedOn: .now,
            pricedOnText: "—",
            fetchedAtText: "—",
            language: nil
        )
        let alternate = PricedCard(
            id: "zoro-alt",
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .onePiece,
            name: "Roronoa Zoro",
            cardNumber: " op01-025 ",
            setName: nil,
            rarity: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            variantName: "altArt",
            imageURL: nil,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: nil,
            pricedOn: .now,
            pricedOnText: "—",
            fetchedAtText: "—",
            language: nil
        )
        let pokemon = ["pikachu-one", "pikachu-two"].map { id in
            PricedCard(
                id: id,
                printingKey: nil,
                variantGroupKey: nil,
                isWishlisted: nil,
                ownedConditionQuantities: nil,
                catalogSets: nil,
                game: .pokemon,
                name: "Pikachu",
                cardNumber: "25",
                setName: nil,
                rarity: nil,
                illustrator: nil,
                englishSearchAlias: nil,
                variantName: nil,
                imageURL: nil,
                marketEstimate: nil,
                conditionEstimates: nil,
                display: nil,
                pricedOn: .now,
                pricedOnText: "—",
                fetchedAtText: "—",
                language: nil
            )
        }
        let groups = CardVariantGroup.group([base] + pokemon + [alternate])
        #expect(groups.map(\.card.id) == ["zoro-foil", "pikachu-one", "pikachu-two"])
        let zoro = try #require(groups.first)
        #expect(zoro.variants == [base, alternate])
        #expect(groups.dropFirst().allSatisfy { $0.variants.count == 1 })
    }

    @Test
    func `Default Pokémon search requests all matches within Pokémon`() async {
        let transport = HistoryPricingTransport(suspended: false)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Akira Egawa"

        await model.performSearch(using: feature)

        #expect(
            await transport.paths == ["/app-api/pricing/search?search_by=all&game=pokemon&query=Akira%20Egawa"]
        )
        #expect(feature.completedSearch?.mode == .all)
        #expect(feature.history.entries.map(\.mode) == [.card])
    }

    @Test
    func `Fresh search omits the game and replays its own history`() async throws {
        let transport = HistoryPricingTransport(suspended: false)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .init(preferences: nil)
        )
        model.query = "Akira Egawa"

        await model.performSearch(using: feature)
        let entry = try #require(feature.history.entries(for: nil).first)
        await model.selectHistory(entry, using: feature)

        let path = "/app-api/pricing/search?search_by=all&query=Akira%20Egawa"
        #expect(await transport.paths == [path, path])
        #expect(model.game == nil)
        #expect(feature.history.entries(for: .pokemon).isEmpty)
    }

    @Test(arguments: [
        TCGSearchScreenModel.PokemonFilter.illustrator,
        .languages([.japanese]),
    ])
    func `Pokémon filters require confirmation in All games`(filter: TCGSearchScreenModel.PokemonFilter) async throws {
        let transport = HistoryPricingTransport(suspended: false)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .init(preferences: nil)
        )
        model.query = "Akira Egawa"
        await model.performSearch(using: feature)
        let initial = feature.completedSearch

        choosePokemonFilter(filter, model: model, feature: feature)
        #expect(model.pendingPokemonFilter == filter)
        model.cancelPokemonFilter()
        #expect(model.game == nil)
        #expect(model.pendingPokemonFilter == nil)
        #expect(feature.completedSearch == initial)
        #expect(await transport.requestCount == 1)

        choosePokemonFilter(filter, model: model, feature: feature)
        let pending = try #require(model.pendingPokemonFilter)
        model.confirmPokemonFilter(pending, using: feature)
        await waitForResults(feature)
        let request = try #require(feature.completedSearch?.request)

        #expect(model.game == .pokemon)
        #expect(request.game == .pokemon)
        #expect(request.mode == (filter == .illustrator ? .illustrator : .all))
        #expect(request.languages == (filter == .languages([.japanese]) ? [.japanese] : []))
        #expect(await transport.requestCount == 2)
    }

    private func choosePokemonFilter(
        _ filter: TCGSearchScreenModel.PokemonFilter,
        model: TCGSearchScreenModel,
        feature: TCGSearch
    ) {
        switch filter {
        case .illustrator: model.updateMode(.illustrator, using: feature)
        case .languages(let selection): model.updateLanguages(selection, using: feature)
        }
    }

    @Test
    func `An old card response cannot replace an illustrator search with identical text`() async {
        let transport = HistoryPricingTransport(suspended: true)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .seconds(60),
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Akira Egawa"
        let first = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 1)
        model.updateMode(.illustrator, using: feature)
        let second = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 2)
        await transport.resume(count: 2)
        await second.value
        await transport.resume(count: 1)
        await first.value
        #expect(feature.completedSearch?.mode == .illustrator)
        #expect(feature.history.entries.map(\.mode) == [.illustrator])
        model.finishEditing(using: feature)
    }

    @Test
    func `Replays illustrator searches and resets mode when switching to One Piece`() async throws {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .seconds(60),
            gameSelection: .pokemonForSearchTests()
        )
        let entry = TCGSearchHistoryEntry(
            id: UUID(),
            game: .pokemon,
            query: "Akira Egawa",
            lastUsedAt: .now,
            mode: .illustrator
        )
        await model.selectHistory(entry, using: feature)
        #expect(model.mode == .illustrator)
        #expect(feature.completedSearch?.mode == .illustrator)
        #expect(feature.results.first?.illustrator == "Akira Egawa")
        #expect(feature.history.entries.first?.mode == .illustrator)
        model.updateGame(.onePiece, using: feature)
        #expect(model.mode == .card)
        #expect(feature.results.isEmpty)
        model.finishEditing(using: feature)
    }

    @Test
    func `Multiple sets filter returned cards locally and all sets restores unknown sets`() async {
        let transport = HistoryPricingTransport(suspended: false)
        await transport.setOutcome(.sets, for: 1)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        await model.performSearch(using: feature)
        let results = feature.results
        let history = feature.history.entries

        #expect(model.availableSetNames(using: feature) == ["Crown Zenith", "Lost Origin"])
        #expect(model.filteredResults(using: feature).count == 4)
        model.setNames = ["Crown Zenith"]
        #expect(model.filteredResults(using: feature).map(\.id) == ["zenith", "zenith-2"])
        #expect(model.availableSetNames(using: feature) == ["Crown Zenith", "Lost Origin"])
        model.setNames.insert("Lost Origin")
        #expect(model.filteredResults(using: feature).map(\.id) == ["zenith", "origin", "zenith-2"])
        model.setNames = []
        #expect(model.filteredResults(using: feature) == results)
        #expect(feature.results == results)
        #expect(feature.history.entries == history)
        #expect(await transport.requestCount == 1)
    }

    @Test
    func `A page with no visible set matches can continue to a matching result`() async throws {
        let transport = HistoryPricingTransport(suspended: false)
        await transport.setOutcome(.firstPage, for: 1)
        await transport.setOutcome(.sets, for: 2)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        await model.performSearch(using: feature)
        model.setNames = ["Crown Zenith"]
        #expect(model.resultGroups(using: feature).isEmpty)
        let pageID = try #require(feature.nextScrollPage)

        await feature.loadNextPage(pageID.cursor, retry: false)

        #expect(model.resultGroups(using: feature).map(\.card.id) == ["zenith-2"])
        #expect(feature.nextScrollPage == nil)
    }

    @Test
    func `Effective query game and language changes immediately reset selected sets`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .seconds(60),
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        await model.performSearch(using: feature)
        model.setNames = ["Crown Zenith"]
        model.updateQuery("Pikachu", using: feature)
        #expect(model.setNames.isEmpty)
        model.setNames = ["Base Set"]
        model.updateQuery("", using: feature)
        #expect(model.setNames.isEmpty)
        model.query = "Giratina"
        model.setNames = ["Crown Zenith"]
        model.updateLanguages([.japanese], using: feature)
        #expect(model.setNames.isEmpty)
        model.setNames = ["Crown Zenith"]
        model.updateGame(.onePiece, using: feature)
        #expect(model.setNames.isEmpty)
        model.finishEditing(using: feature)
    }

    @Test
    func `Unchanged inputs refreshing and returning preserve selected sets`() async {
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
        await model.performSearch(using: feature)
        model.setNames = ["Crown Zenith"]
        model.updateQuery(" Giratina ", using: feature)
        model.updateGame(.pokemon, using: feature)
        model.updateLanguages([.english, .japanese], using: feature)
        #expect(model.setNames == ["Crown Zenith"])
        await model.performSearch(using: feature)
        #expect(model.setNames == ["Crown Zenith"])
        model.finishEditing(using: feature)
        model.resumeSearchIfNeeded(using: feature)
        #expect(model.setNames == ["Crown Zenith"])
        #expect(model.filteredResults(using: feature) == feature.results)
    }

    @Test
    func `History selection resets sets only when effective query or game changes`() async throws {
        let history = TCGSearchHistoryStore(defaults: nil, now: Date.init)
        history.record(query: "Giratina", game: .pokemon, mode: .card)
        let same = try #require(history.entries.first)
        history.record(query: "Pikachu", game: .pokemon, mode: .card)
        let different = try #require(history.entries.first)
        history.record(query: "Pikachu", game: .onePiece, mode: .card)
        let otherGame = try #require(history.entries.first)
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: history,
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = " Giratina "
        model.setNames = ["Crown Zenith"]
        await model.selectHistory(same, using: feature)
        #expect(model.setNames == ["Crown Zenith"])
        await model.selectHistory(different, using: feature)
        #expect(model.setNames.isEmpty)
        model.setNames = ["Base Set"]
        await model.selectHistory(otherGame, using: feature)
        #expect(model.setNames.isEmpty)
        #expect(model.game == .onePiece)
    }

    @Test
    func `A selected set missing after refresh remains available and can be cleared`() async {
        let transport = HistoryPricingTransport(suspended: false)
        await transport.setOutcome(.sets, for: 1)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        await model.performSearch(using: feature)
        model.setNames = ["Crown Zenith"]
        await model.performSearch(using: feature)

        #expect(model.filteredResults(using: feature).isEmpty)
        #expect(model.availableSetNames(using: feature) == ["Crown Zenith"])
        #expect(feature.results.count == 1)
        model.setNames = []
        #expect(model.filteredResults(using: feature) == feature.results)
    }

    @Test
    func `Unchanged effective inputs retain cards and the pending history candidate`() async {
        let transport = HistoryPricingTransport(suspended: true)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .pokemonForSearchTests()
        )
        model.updateQuery("Giratina", using: feature)
        await transport.waitUntilStarted(count: 1)
        model.updateQuery("  Giratina  ", using: feature)
        #expect(feature.isSearching)
        await transport.resume(count: 1)
        await waitForResults(feature)
        let cards = feature.results

        model.updateQuery("Giratina", using: feature)
        model.updateGame(.pokemon, using: feature)
        model.updateLanguages([.english, .japanese], using: feature)

        #expect(feature.results == cards)
        #expect(feature.hasSearched)
        #expect(await transport.requestCount == 1)
        #expect(model.languages == [.english, .japanese])
        model.finishEditing(using: feature)
        #expect(feature.history.entries.map(\.query) == ["Giratina"])
    }

    @Test
    func `Refreshing the same search retains cards until their replacement arrives`() async {
        let transport = HistoryPricingTransport(suspended: true)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        await completeSearch(model: model, feature: feature, transport: transport)
        let cards = feature.results
        let identity = feature.completedSearch
        await transport.setOutcome(.updated, for: 2)
        let refresh = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 2)

        #expect(feature.isSearching)
        #expect(feature.results == cards)
        #expect(feature.completedSearch == identity)
        await transport.resume(count: 2)
        await refresh.value
        #expect(!feature.isSearching)
        #expect(feature.results.count == 1)
        #expect(feature.results != cards)
        #expect(feature.completedSearch == identity)
        #expect(feature.history.entries.count == 1)
    }

    @Test
    func `An empty refresh clears retained cards after the response arrives`() async {
        let transport = HistoryPricingTransport(suspended: true)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        await completeSearch(model: model, feature: feature, transport: transport)
        let entries = feature.history.entries
        await transport.setOutcome(.empty, for: 2)
        let refresh = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 2)
        #expect(!feature.results.isEmpty)
        await transport.resume(count: 2)
        await refresh.value

        #expect(feature.results.isEmpty)
        #expect(feature.hasSearched)
        #expect(feature.history.entries == entries)
    }

    @Test
    func `A failed refresh retains matching cards without updating history`() async {
        let transport = HistoryPricingTransport(suspended: true)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        await completeSearch(model: model, feature: feature, transport: transport)
        let cards = feature.results
        let entries = feature.history.entries
        await transport.setOutcome(.unavailable, for: 2)
        let refresh = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 2)
        #expect(feature.results == cards)
        await transport.resume(count: 2)
        await refresh.value

        #expect(feature.results == cards)
        #expect(feature.hasSearched)
        #expect(model.toast != nil)
        #expect(feature.history.entries == entries)
    }

    @Test
    func `Changed query game and language inputs clear cards immediately`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .seconds(60),
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        await model.performSearch(using: feature)
        model.updateQuery("Pikachu", using: feature)
        #expect(feature.results.isEmpty)
        #expect(!feature.hasSearched)
        await model.performSearch(using: feature)
        model.updateLanguages([.japanese], using: feature)
        #expect(feature.results.isEmpty)
        #expect(!feature.hasSearched)
        model.languages = [.english]
        await model.performSearch(using: feature)
        model.updateGame(.onePiece, using: feature)
        #expect(feature.results.isEmpty)
        #expect(!feature.hasSearched)
        model.finishEditing(using: feature)
    }

    private func completeSearch(
        model: TCGSearchScreenModel,
        feature: TCGSearch,
        transport: HistoryPricingTransport
    ) async {
        let task = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 1)
        await transport.resume(count: 1)
        await task.value
        #expect(!feature.results.isEmpty)
    }

    @Test
    func `Reusing history retains the current language filter`() async throws {
        let history = TCGSearchHistoryStore(defaults: nil, now: Date.init)
        history.record(query: "Giratina", game: .pokemon, mode: .card)
        let entry = try #require(history.entries.first)
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: history,
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.languages = [.japanese]

        await model.selectHistory(entry, using: feature)

        #expect(model.languages == [.japanese])
        #expect(feature.hasSearched)
        #expect(feature.results.isEmpty)
        #expect(history.entries == [entry])

        model.updateLanguages([.english], using: feature)
        await model.performSearch(using: feature)
        #expect(feature.results == [PreviewTCGPricingClient.samplePricedCards[1]])
        #expect(history.entries.count == 1)
    }

    @Test
    func `Restores the last selected game and its language filters without submitting a search`() throws {
        let suiteName = "TCGSearchTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: preferences,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: preferences)
        )
        #expect(model.game == nil)
        model.updateGame(.pokemon, using: feature)
        model.languages = [.japanese]
        model.updateGame(.onePiece, using: feature)
        #expect(model.languages.isEmpty)
        model.languages = [.english]

        let restored = TCGSearchScreenModel(
            preferences: preferences,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: preferences)
        )
        #expect(restored.game == .onePiece)
        #expect(restored.languages == [.english])
        #expect(!feature.hasSearched)

        restored.updateGame(.pokemon, using: feature)
        #expect(restored.languages == [.japanese])
        let switchedBack = TCGSearchScreenModel(
            preferences: preferences,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: preferences)
        )
        #expect(switchedBack.game == .pokemon)
        #expect(switchedBack.languages == [.japanese])
    }

    @Test
    func `An unknown stored game restores All games without a language restriction`() throws {
        let suiteName = "TCGSearchTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        preferences.set("unknown", forKey: "TCGSearch.game")
        preferences.set(["ja"], forKey: "TCGSearch.languages.pokemon")

        let model = TCGSearchScreenModel(
            preferences: preferences,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: preferences)
        )

        #expect(model.game == nil)
        #expect(model.languages.isEmpty)
    }

    @Test
    func `Reusing a search from another game remembers that game`() async throws {
        let suiteName = "TCGSearchTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        let history = TCGSearchHistoryStore(defaults: nil, now: Date.init)
        history.record(query: "Luffy", game: .onePiece, mode: .card)
        let entry = try #require(history.entries.first)
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: history,
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: preferences,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: preferences)
        )

        await model.selectHistory(entry, using: feature)

        #expect(
            TCGSearchScreenModel(
                preferences: preferences,
                debounce: CardQueryConfiguration.queryDebounce,
                gameSelection: .init(preferences: preferences)
            ).game
                == .onePiece
        )
    }

    @Test(arguments: [["invalid"], ["ja", "invalid"]])
    func `Invalid stored selections default to all languages`(codes: [String]) throws {
        let suiteName = "TCGSearchTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        preferences.set(codes, forKey: "TCGSearch.languages.pokemon")
        preferences.set("pokemon", forKey: "TCGSearch.game")
        let model = TCGSearchScreenModel(
            preferences: preferences,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: preferences)
        )

        #expect(model.languages.isEmpty)
    }

    @Test
    func `Unsupported stored One Piece languages default to all languages`() throws {
        let suiteName = "TCGSearchTests.\(UUID().uuidString)"
        let preferences = try #require(UserDefaults(suiteName: suiteName))
        defer { preferences.removePersistentDomain(forName: suiteName) }
        preferences.set(["ja"], forKey: "TCGSearch.languages.one_piece")
        let model = TCGSearchScreenModel(
            preferences: preferences,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: preferences)
        )
        model.game = .onePiece

        #expect(model.languages.isEmpty)
    }

    @Test
    func `Submitting forwards the current language filter`() async {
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
        model.languages = [.japanese]
        await model.performSearch(using: feature)

        #expect(feature.hasSearched)
        #expect(feature.results.isEmpty)
        model.languages = [.english]
        await model.performSearch(using: feature)
        #expect(feature.results == [PreviewTCGPricingClient.samplePricedCards[1]])
    }

    @Test
    func `Short queries clear results even with a language filter`() async throws {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        try await feature.search(
            .init(game: .pokemon, query: "Giratina", languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        .get()
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "x"
        model.languages = [.japanese]
        model.scheduleSearch(using: feature)

        #expect(!feature.hasSearched)
        #expect(feature.results.isEmpty)
    }

    @Test
    func `Explicit submission saves a trimmed query only after matching cards arrive`() async {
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
        model.query = "  Giratina  "
        await model.performSearch(using: feature)

        #expect(feature.history.entries.map(\.query) == ["Giratina"])
        #expect(!feature.results.isEmpty)
        model.finishEditing(using: feature)
        #expect(feature.history.entries.count == 1)
    }

    @Test
    func `Empty results errors and short terms never enter history`() async {
        let empty = TCGSearch(
            client: .preview(pricingOutcome: .noResults),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let failure = TCGSearch(
            client: .preview(pricingOutcome: .serverUnavailable),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Missing card"
        await model.performSearch(using: empty)
        model.finishEditing(using: empty)
        await model.performSearch(using: failure)
        model.finishEditing(using: failure)
        model.query = " x "
        await model.performSearch(using: empty)

        #expect(empty.history.entries.isEmpty)
        #expect(failure.history.entries.isEmpty)
        #expect(model.toast != nil)
    }

    @Test
    func `Automatic results save only the final query when clearing the field`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .pokemonForSearchTests()
        )
        model.updateQuery("Gira", using: feature)
        await waitForResults(feature)
        #expect(feature.history.entries.isEmpty)
        model.updateQuery("Giratina", using: feature)
        await waitForResults(feature)
        model.updateQuery("", using: feature)

        #expect(feature.history.entries.map(\.query) == ["Giratina"])
        #expect(feature.results.isEmpty)
    }

    @Test
    func `Editing invalidates a previous matching query when the final query has no results`() async {
        let history = TCGSearchHistoryStore(defaults: nil, now: Date.init)
        let matches = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: history,
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let empty = TCGSearch(
            client: .preview(pricingOutcome: .noResults),
            history: history,
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .pokemonForSearchTests()
        )
        model.updateQuery("Giratina", using: matches)
        await waitForResults(matches)
        model.updateQuery("Missing", using: empty)
        await waitForResults(empty)
        model.finishEditing(using: empty)

        #expect(history.entries.isEmpty)
    }

    @Test
    func `Changing games records the old game and leaving records the new game`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .pokemonForSearchTests()
        )
        model.updateQuery("Giratina", using: feature)
        await waitForResults(feature)
        model.updateGame(.onePiece, using: feature)
        model.updateQuery("Nami", using: feature)
        await waitForResults(feature)
        model.finishEditing(using: feature)

        #expect(feature.history.entries(for: .pokemon).map(\.query) == ["Giratina"])
        #expect(feature.history.entries(for: .onePiece).map(\.query) == ["Nami"])
    }

    @Test
    func `Clearing history discards a pending candidate so leaving does not restore it`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .pokemonForSearchTests()
        )
        model.updateQuery("Giratina", using: feature)
        await waitForResults(feature)
        model.clearHistory(using: feature)
        model.finishEditing(using: feature)

        #expect(feature.history.entries.isEmpty)
    }

    @Test
    func `Selecting history fills the query dismisses focus and requests fresh results once`() async throws {
        let transport = HistoryPricingTransport(suspended: true)
        let feature = makeFeature(transport: transport)
        feature.history.record(query: "Giratina", game: .pokemon, mode: .card)
        let entry = try #require(feature.history.entries.first)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .seconds(30),
            gameSelection: .pokemonForSearchTests()
        )
        model.isSearchFocused = true
        let selection = Task { await model.selectHistory(entry, using: feature) }
        await transport.waitUntilStarted(count: 1)
        model.resumeSearchIfNeeded(using: feature)
        await transport.resume(count: 1)
        await selection.value

        #expect(model.query == "Giratina")
        #expect(model.game == .pokemon)
        #expect(!model.isSearchFocused)
        #expect(await transport.requestCount == 1)
        #expect(feature.results.count == 1)
        #expect(feature.history.entries.count == 1)
    }

    @Test
    func `Leaving while a response is in flight prevents it from populating results or history`() async {
        let transport = HistoryPricingTransport(suspended: true)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        let task = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 1)
        model.finishEditing(using: feature)
        await transport.resume(count: 1)
        await task.value

        #expect(feature.results.isEmpty)
        #expect(feature.history.entries.isEmpty)
        #expect(!feature.isSearching)
    }

    @Test
    func `A superseded response cannot replace or record the newer query`() async {
        let transport = HistoryPricingTransport(suspended: true)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Old query"
        let first = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 1)
        model.query = "New query"
        let second = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 2)
        await transport.resume(count: 2)
        await second.value
        await transport.resume(count: 1)
        await first.value

        #expect(feature.history.entries.map(\.query) == ["New query"])
        #expect(feature.results.count == 1)
        #expect(model.toast == nil)
    }

    @Test
    func `A cancelled request never records a successful response`() async {
        let transport = HistoryPricingTransport(suspended: true)
        let feature = makeFeature(transport: transport)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .pokemonForSearchTests()
        )
        model.query = "Giratina"
        let task = Task { await model.performSearch(using: feature) }
        await transport.waitUntilStarted(count: 1)
        task.cancel()
        await transport.resume(count: 1)
        await task.value

        #expect(feature.history.entries.isEmpty)
        #expect(feature.results.isEmpty)
        #expect(!feature.isSearching)
    }

    @Test
    func `Returning to search resumes an unfinished query`() async {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .pokemonForSearchTests()
        )
        model.updateQuery("Giratina", using: feature)
        model.finishEditing(using: feature)
        model.resumeSearchIfNeeded(using: feature)
        await waitForResults(feature)
        model.finishEditing(using: feature)

        #expect(feature.history.entries.map(\.query) == ["Giratina"])
        #expect(feature.results.count == 1)
    }

    @Test
    func `Removing a different history entry preserves the final matching query`() async throws {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        feature.history.record(query: "Pikachu", game: .pokemon, mode: .card)
        let entry = try #require(feature.history.entries.first)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: .zero,
            gameSelection: .pokemonForSearchTests()
        )
        model.updateQuery("Giratina", using: feature)
        await waitForResults(feature)
        model.removeHistory(entry, using: feature)
        model.finishEditing(using: feature)

        #expect(feature.history.entries.map(\.query) == ["Giratina"])
    }

    private func waitForResults(_ feature: TCGSearch) async {
        let deadline = ContinuousClock.now + .seconds(3)
        while !feature.hasSearched && ContinuousClock.now < deadline { await Task.yield() }
        #expect(feature.hasSearched)
    }

    private func makeFeature(transport: HistoryPricingTransport) -> TCGSearch {
        TCGSearch(
            client: .default(
                transport: transport,
                credentialsKeychainKey: "history-test-credentials",
                credentialsStore: InMemoryCredentialsStore()
            ),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
    }
}

@MainActor
extension TCGGameSelection {
    static func pokemonForSearchTests() -> TCGGameSelection {
        let selection = TCGGameSelection(preferences: nil)
        selection.game = .pokemon
        return selection
    }
}

actor HistoryPricingTransport: ClientTransport {
    enum Outcome { case matches, updated, empty, unavailable, sets, firstPage, ownedFirstPage, groupedUSD, groupedEUR }

    private var outcomes: [Int: Outcome] = [:]

    func setOutcome(_ outcome: Outcome, for request: Int) { outcomes[request] = outcome }

    private(set) var requestCount = 0
    private(set) var paths: [String] = []
    private let suspended: Bool
    private var continuations: [Int: CheckedContinuation<Void, Never>] = [:]
    private var started: [Int: CheckedContinuation<Void, Never>] = [:]

    init(suspended: Bool) { self.suspended = suspended }

    func waitUntilStarted(count: Int) async {
        if requestCount >= count { return }
        await withCheckedContinuation { started[count] = $0 }
    }

    func resume(count: Int) {
        continuations.removeValue(forKey: count)?.resume()
    }

    func send(
        _ request: HTTPRequest,
        body _: HTTPBody?,
        baseURL _: URL,
        operationID _: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        paths.append(request.path ?? "")
        requestCount += 1
        let request = requestCount
        if suspended {
            await withCheckedContinuation {
                continuations[request] = $0
                started.removeValue(forKey: request)?.resume()
            }
        }
        let outcome = outcomes[request] ?? .matches
        if outcome == .unavailable { return (HTTPResponse(status: .serviceUnavailable), HTTPBody("{}")) }
        if outcome == .empty { return (HTTPResponse(status: .ok), HTTPBody(#"{"entries": [], "next_cursor": null}"#)) }
        if outcome == .groupedUSD {
            return try groupedVariants(amounts: [5, 10], currency: "USD", symbol: "$", text: "$5.00–$10.00")
        }
        if outcome == .groupedEUR {
            return try groupedVariants(amounts: [4, 8], currency: "EUR", symbol: "€", text: "€4.00–€8.00")
        }
        if outcome == .sets {
            let cards: [(String, String?)] = [
                ("zenith", "Crown Zenith"),
                ("origin", "Lost Origin"),
                ("zenith-2", "Crown Zenith"),
                ("unknown", nil),
            ]
            let entries = cards.map { id, setName in
                var card: [String: Any] = [
                    "id": id,
                    "game": "pokemon",
                    "name": "Giratina",
                    "card_number": "GG69",
                    "headline": ["amount": 10, "currency": "USD", "metric": "lowest_near_mint"],
                    "market": ["condition": "near_mint", "currency": "USD", "low": 10, "market": 10],
                    "display": [
                        "preferred_currency": "USD",
                        "conversion_unavailable": false,
                        "priced_on_text": "Oct 2, 2026",
                        "fetched_at_text": "Oct 2, 2026, 12:00 PM",
                        "headline": [
                            "amount": 10,
                            "amount_text": "$10.00",
                            "currency": "USD",
                            "metric": "lowest_near_mint",
                        ],
                        "market": ["condition": "near_mint", "currency": "USD", "market": 10, "market_text": "$10.00"],
                    ],
                    "priced_on": "2026-10-02T00:00:00.000Z",
                    "fetched_at": "2026-10-02T12:00:00.000Z",
                ]
                card["set_name"] = setName
                return card
            }
            let data = try JSONSerialization.data(withJSONObject: ["entries": entries, "next_cursor": NSNull()])
            return (HTTPResponse(status: .ok), HTTPBody(data))
        }
        let amount = outcome == .updated ? 20 : 10
        let currency = outcome == .updated ? "EUR" : "USD"
        let amountText = outcome == .updated ? "€20.00" : "$10.00"
        let isFirstPage = outcome == .firstPage || outcome == .ownedFirstPage
        let id = isFirstPage ? "zenith" : "giratina"
        let nextCursor = isFirstPage ? "\"continue-search\"" : "null"
        let ownership = outcome == .ownedFirstPage ? #"[{"condition":"near_mint","quantity":2}]"# : "[]"
        let body = """
            {
              "next_cursor": \(nextCursor),
              "entries": [{
                "id": "\(id)", "game": "pokemon", "name": "Giratina", "card_number": "GG69",
                "owned_condition_quantities": \(ownership),
                "rarity": "Rare", "headline": {"amount": \(amount), "currency": "USD", "metric": "lowest_near_mint"},
                "market": {"condition": "near_mint", "currency": "USD", "low": 10, "market": 10},
                "display": {"preferred_currency": "\(currency)", "conversion_unavailable": false,
                  "priced_on_text": "Oct 2, 2026", "fetched_at_text": "Oct 2, 2026, 12:00 PM",
                  "headline": {"amount": \(amount), "amount_text": "\(amountText)", "currency": "\(currency)",
                    "metric": "lowest_near_mint"},
                  "market": {"condition": "near_mint", "currency": "USD", "market": 10, "market_text": "$10.00"}},
                "priced_on": "2026-10-02T00:00:00.000Z", "fetched_at": "2026-10-02T12:00:00.000Z"
              }]
            }
            """
        return (HTTPResponse(status: .ok), HTTPBody(body))
    }

    private func groupedVariants(amounts: [Int], currency: String, symbol: String, text: String) throws -> (
        HTTPResponse, HTTPBody?
    ) {
        let ids = amounts.indices
        let entries = ids.map { index -> [String: Any] in
            let headline: [String: Any] = [
                "amount": amounts[index],
                "amount_text": "\(symbol)\(amounts[index]).00",
                "currency": currency,
                "metric": "lowest_near_mint",
            ]
            return [
                "id": "zoro-\(index)",
                "game": "one_piece",
                "name": "Roronoa Zoro",
                "card_number": "OP01-025",
                "display": [
                    "preferred_currency": currency,
                    "conversion_unavailable": false,
                    "headline": headline,
                    "priced_on_text": "Oct 2, 2026",
                    "fetched_at_text": "Oct 2, 2026, 12:00 PM",
                    "headline_text": text,
                ],
                "priced_on": "2026-10-02T00:00:00.000Z",
                "fetched_at": "2026-10-02T12:00:00.000Z",
            ]
        }
        let data = try JSONSerialization.data(withJSONObject: ["entries": entries, "next_cursor": NSNull()])
        return (HTTPResponse(status: .ok), HTTPBody(data))
    }
}
