import Foundation
import KamaalLogger
import TCGCollectionsCore
import TCGModels
import TCGUtils
import Testing

@testable import TCGCards
@testable import TCGClient

@MainActor
struct TCGCollectionsTests {
    @Test func `Startup reads leave the active account snapshot and subsequent writes isolated`() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let alice = "alice@example.test"
        let bob = "bob@example.test"
        let aliceCard = try #require(PreviewTCGCardsClient.sampleCards.first)
        let bobCard = try #require(PreviewTCGCardsClient.sampleCards.last)
        let aliceRow = CardWithPrice(
            card: aliceCard,
            price: nil,
            imageURL: nil,
            contentHash: nil,
            searchIdentifiers: nil
        )
        let bobRow = CardWithPrice(card: bobCard, price: nil, imageURL: nil, contentHash: nil, searchIdentifiers: nil)
        let cache = CollectionSnapshotCache(root: directory)

        cache.useAccount(alice)
        cache.save([aliceRow], for: .allCards)
        cache.useAccount(bob)
        #expect(cache.rows(for: .allCards) == nil)
        let aliceStartup = try #require(await cache.startupRows(for: alice))
        #expect(aliceStartup.cards == [aliceRow])
        #expect(cache.rows(for: .allCards) == nil)
        cache.save([bobRow], for: .allCards)
        cache.useAccount(nil)
        #expect(cache.rows(for: .allCards) == nil)
        cache.useAccount(alice)
        #expect(cache.rows(for: .allCards) == [aliceRow])
        cache.useAccount(bob)
        #expect(cache.rows(for: .allCards) == [bobRow])
    }

    @Test func `Startup cache restores rows across stored scopes for one account`() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = CollectionSnapshotCache(root: directory)
        let account = "owner@example.test"
        let first = try #require(PreviewTCGCardsClient.sampleCards.first)
        let second = try #require(PreviewTCGCardsClient.sampleCards.last)
        let firstRow = CardWithPrice(card: first, price: nil, imageURL: nil, contentHash: nil, searchIdentifiers: nil)
        let pricedFirst = CardWithPrice(
            card: first,
            price: PreviewTCGCardsClient.price(for: first),
            imageURL: nil,
            contentHash: nil,
            searchIdentifiers: nil
        )
        let secondRow = CardWithPrice(card: second, price: nil, imageURL: nil, contentHash: nil, searchIdentifiers: nil)

        cache.useAccount(account)
        cache.save([firstRow], for: .allCards)
        cache.save([secondRow], for: .init(query: second.name))
        cache.save(
            [pricedFirst, secondRow],
            for: .init(collectionID: CardsTestIDs.primary, pageID: CardsTestIDs.secondary, revision: 1)
        )
        cache.invalidateReads()

        #expect(cache.containsSnapshot(for: account))
        #expect(!cache.containsSnapshot(for: "other@example.test"))
        let preview = try #require(await cache.startupRows(for: account))
        #expect(Set(preview.cards) == [pricedFirst, secondRow])
        #expect(await cache.startupRows(for: "other@example.test") == nil)
    }

    @Test func `Offline collections restore multiple layouts and offer a list when the layout is missing`() async throws
    {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = CollectionSnapshotCache(root: directory)
        let account = "owner@example.test"
        let card = try #require(PreviewTCGCardsClient.sampleCards.first)
        let row = CardWithPrice(card: card, price: nil, imageURL: nil, contentHash: nil, searchIdentifiers: nil)
        let first = CollectionTestFixtures.collection(columns: 3, rows: 3, pages: [])
        let second = CardBinderCollection(
            id: CardsTestIDs.secondary,
            name: "Second binder",
            isUnfiled: false,
            columns: 1,
            rows: 1,
            revision: 1,
            pages: [],
            kind: .regular,
            dependencyOnly: nil,
            wishlistPreviews: nil
        )
        let list = CardCollectionSummary(
            id: CardsTestIDs.third,
            name: "Unfiled",
            isUnfiled: true,
            revision: 0,
            kind: .regular,
            dependencyOnly: nil
        )
        let summaryOnly = CardCollectionSummary(
            id: UUID(),
            name: "Unopened",
            isUnfiled: false,
            revision: 0,
            kind: .regular,
            dependencyOnly: nil
        )
        let summaries = [first.summary, second.summary, list, summaryOnly]
        cache.useAccount(account)
        cache.save([row], for: .allCards)
        cache.saveCollections(summaries, selected: first)
        cache.saveCollections(summaries, selected: second)
        let saved = try #require(await cache.savedCollection(for: account))

        let client = TCGClient.preview(cardsOutcome: .serverUnavailable)
        let cards = TCGCards(
            client: client,
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        cards.useDownloadedCards(saved.cards)
        let collections = TCGCollections(
            client: client,
            defaults: nil,
            logger: TCGLogging.logger(from: TCGCollections.self)
        )
        collections.useDownload(saved)

        #expect(Set(collections.namedCollections) == Set(summaries))
        await collections.select(.named(first.id), using: cards, loadsList: true)
        #expect(collections.selected == first)
        await collections.select(.named(second.id), using: cards, loadsList: true)
        #expect(collections.selected == second)
        await collections.select(.named(list.id), using: cards, loadsList: true)
        #expect(collections.selected == nil)
        #expect(collections.hasSavedCards(in: list))
        #expect(cards.cards == [row])
        await collections.select(.named(summaryOnly.id), using: cards, loadsList: true)
        #expect(collections.selectedSummary == summaryOnly)
        #expect(cards.selectedCollectionSummary == summaryOnly)
        #expect(!collections.hasSavedCards(in: summaryOnly))
        #expect(cards.cards.isEmpty)
    }

    @Test func `A confirmed deletion suppresses an older copy from the download`() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = CollectionSnapshotCache(root: directory)
        let account = "owner@example.test"
        let card = try #require(PreviewTCGCardsClient.sampleCards.first)
        let row = CardWithPrice(card: card, price: nil, imageURL: nil, contentHash: nil, searchIdentifiers: nil)
        let layout = CollectionTestFixtures.collection(columns: 3, rows: 3, pages: [])
        cache.useAccount(account)
        cache.save([row], for: .allCards)
        cache.saveCollections([layout.summary], selected: layout)
        cache.removeCard(card.id)
        cache.removeCollection(layout.id)

        let cached = try #require(await cache.savedCollection(for: account))
        let saved = cached.including(cards: [row], layouts: [layout])

        #expect(saved.isEmpty)
        #expect(saved.layouts.isEmpty)
    }

    @Test func `Wishlist reopens by account and keeps card form context only within a session`() async throws {
        let suite = "TCG.collections.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let directory = URL.temporaryDirectory.appending(path: suite, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let client = TCGClient.preview(hasValidCredentials: false)
        let cards = TCGCards(
            client: client,
            snapshot: CollectionSnapshotCache(root: directory),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let collections = TCGCollections(
            client: client,
            defaults: defaults,
            logger: TCGLogging.logger(from: TCGCollections.self)
        )
        let account = "wishlist@example.test"
        collections.startSession(account: account, cards: cards, seed: ([], []))
        #expect(await collections.createAndSelect(.init(name: "Favorites", kind: .regular, layout: nil), using: cards))
        let favorites = try #require(collections.selectedID)

        await collections.select(.system(.wishlist), using: cards, loadsList: true)
        await collections.reload(using: cards, force: true, loadsList: false)
        #expect(collections.destination == .system(.wishlist))
        #expect(collections.cardFormCollectionID == favorites)
        #expect(cards.selectedCollection == nil)
        collections.stopLiveLoading(using: cards)

        let reopenedCards = TCGCards(
            client: client,
            snapshot: CollectionSnapshotCache(root: directory),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let reopened = TCGCollections(
            client: client,
            defaults: defaults,
            logger: TCGLogging.logger(from: TCGCollections.self)
        )
        reopened.startSession(account: "other@example.test", cards: reopenedCards, seed: ([], []))
        #expect(reopened.destination == .allCards)
        reopened.startSession(account: account, cards: reopenedCards, seed: ([], []))
        #expect(reopened.destination == .system(.wishlist))
        #expect(reopened.cardFormCollectionID == nil)
        #expect(reopened.destination.available(in: [.allCards]) == .allCards)
        #expect(CollectionPreferences(defaults: defaults).restoreDestination(account: account) == .system(.wishlist))

        await reopened.select(.allCards, using: reopenedCards, loadsList: false)
        reopened.stopLiveLoading(using: reopenedCards)
        reopened.startSession(account: account, cards: reopenedCards, seed: ([], []))
        #expect(reopened.destination == .allCards)
    }

    @Test func `A reopened named collection falls back to All cards when deleted`() async throws {
        let suite = "TCG.collections.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let directory = URL.temporaryDirectory.appending(path: suite, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let client = TCGClient.preview(hasValidCredentials: false)
        let account = "favorites@example.test"
        let cards = TCGCards(
            client: client,
            snapshot: CollectionSnapshotCache(root: directory),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let collections = TCGCollections(
            client: client,
            defaults: defaults,
            logger: TCGLogging.logger(from: TCGCollections.self)
        )
        collections.startSession(account: account, cards: cards, seed: ([], []))
        #expect(await collections.createAndSelect(.init(name: "Favorites", kind: .regular, layout: nil), using: cards))
        let binder = try #require(collections.selected)
        collections.stopLiveLoading(using: cards)

        let reopenedCards = TCGCards(
            client: client,
            snapshot: CollectionSnapshotCache(root: directory),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let reopened = TCGCollections(
            client: client,
            defaults: defaults,
            logger: TCGLogging.logger(from: TCGCollections.self)
        )
        reopened.startSession(account: account, cards: reopenedCards, seed: ([], []))
        #expect(reopened.destination == .named(binder.id))
        #expect(reopened.selected == binder)
        #expect(await reopened.delete(binder, using: reopenedCards))
        #expect(reopened.destination == .allCards)
        #expect(CollectionPreferences(defaults: defaults).restoreDestination(account: account) == .allCards)
    }

    @Test func `Downloaded collections include empty binders and Unfiled and load binder pages locally`() async throws {
        let client = TCGClient.preview(cardsOutcome: .serverUnavailable)
        let cards = TCGCards(
            client: client,
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let holder = LogHolder(max: nil)
        let collections = TCGCollections(
            client: client,
            defaults: nil,
            logger: KamaalLogger(from: TCGCollections.self, holder: holder)
        )
        let savedCards = PreviewTCGCardsClient.sampleCards.map { card in
            CardWithPrice(
                card: card,
                price: .init(cardId: card.id, status: .unavailable, price: nil, valuation: nil),
                imageURL: nil,
                contentHash: nil,
                searchIdentifiers: nil
            )
        }
        let first = try #require(savedCards.first)
        let page = BinderPage(
            id: CardsTestIDs.secondary,
            slots: [
                .init(
                    row: 0,
                    column: 0,
                    cardID: first.card.id,
                    quantity: 1,
                    id: nil,
                    label: nil,
                    wishlistPrintingKey: nil
                )
            ]
        )
        let favorites = CollectionTestFixtures.collection(columns: 3, rows: 3, pages: [page])
        let empty = CardBinderCollection(
            id: CardsTestIDs.third,
            name: "Empty binder",
            isUnfiled: false,
            columns: 3,
            rows: 3,
            revision: 0,
            pages: [CollectionTestFixtures.emptyPage],
            kind: .regular,
            dependencyOnly: nil,
            wishlistPreviews: nil
        )
        let unfiled = CardBinderCollection(
            id: CardsTestIDs.secondary,
            name: "Unfiled",
            isUnfiled: true,
            columns: 3,
            rows: 3,
            revision: 0,
            pages: [],
            kind: .regular,
            dependencyOnly: nil,
            wishlistPreviews: nil
        )
        cards.useDownloadedCards(savedCards)
        collections.useDownload(cards: savedCards, collections: [favorites, empty, unfiled])

        #expect(Set(collections.namedCollections.map(\.id)) == [favorites.id, empty.id, unfiled.id])
        await collections.select(.named(favorites.id), using: cards, loadsList: true)
        #expect(try await collections.page(page.id, using: cards, force: false).get().cards == [first])
        await collections.select(.named(empty.id), using: cards, loadsList: true)
        #expect(
            try await collections.page(CollectionTestFixtures.emptyPage.id, using: cards, force: false).get().cards
                .isEmpty
        )
        let pageLogs = await holder.logs
        #expect(
            pageLogs.map(\.message) == [
                "collection.page.started",
                "collection.page.completed",
                "collection.page.started",
                "collection.page.completed",
            ]
        )
        let completed = pageLogs.filter { $0.message == "collection.page.completed" }
        #expect(completed.allSatisfy { $0.fields().contains(.init("source", "offline", privacy: .public)) })
        let resultCounts = completed.compactMap { $0.fields().first { $0.name == "result_count" }?.value.displayText }
        #expect(resultCounts == ["1", "0"])

        await collections.select(.named(unfiled.id), using: cards, loadsList: true)
        #expect(cards.cards == savedCards.filter { $0.card.collectionID == nil })
        await collections.select(.allCards, using: cards, loadsList: true)
        #expect(Set(cards.cards) == Set(savedCards))

        cards.useDownloadedCards(Array(savedCards.reversed()))
        let filters = CardListFilters(
            game: nil,
            setNames: [],
            illustrators: [],
            query: nil,
            rarity: nil,
            sort: .updatedAtDescending,
            tagID: nil,
            languages: []
        )
        try await cards.load(filters: filters).get()
        #expect(cards.cards.map(\.card.id) == savedCards.map(\.card.id))
    }

    @Test func `Creating a collection from a card draft preserves the draft and the browsed collection`() async throws {
        let context = try await CollectionTestFixtures.selectedContext()
        let previous = try #require(context.collections.selectedID)
        let model = TCGCardFormScreenModel(
            mode: .add(PreviewTCGPricingClient.samplePricedCards[0]),
            initialValues: nil
        )
        model.configureCollection(currentID: previous, unfiledID: context.collections.unfiled?.id)
        model.values.quantities = [.nearMint: 3]
        model.values.notes = "Keep this draft"
        var expected = model.values
        try await model.createCollection(name: " Favorites ", using: context.collections).get()
        let destination = try #require(model.values.collectionID)
        expected.collectionID = destination
        #expect(model.values == expected)
        #expect(destination != previous)
        #expect(context.collections.collections.first(where: { $0.id == destination })?.name == "Favorites")
        #expect(context.collections.selectedID == previous)
        #expect(context.cards.selectedCollection?.id == previous)
        #expect(!context.collections.isWorking)
        await context.collections.reload(using: context.cards, force: true, loadsList: true)
        #expect(context.collections.collections.contains(where: { $0.id == destination }))
        #expect(model.values == expected)
    }

    @Test func `Creating and deleting a collection changes selection and falls back to All cards`() async throws {
        let context = try await CollectionTestFixtures.selectedContext()
        let cards = context.cards
        let collections = context.collections
        await collections.select(.allCards, using: cards, loadsList: true)
        #expect(collections.selected == nil)
        #expect(await collections.createAndSelect(.init(name: "Favorites", kind: .regular, layout: nil), using: cards))
        let favorites = try #require(collections.selected)
        #expect(favorites.name == "Favorites")
        await collections.reload(using: cards, force: true, loadsList: true)
        #expect(collections.selectedID == favorites.id)
        #expect(await collections.delete(favorites, using: cards))
        #expect(collections.selectedID == nil)
        #expect(cards.selectedCollection == nil)
    }

    @Test func `Binder creation records its outcome without the binder name`() async throws {
        let holder = LogHolder(max: 8)
        let collections = TCGCollections(
            client: .preview(hasValidCredentials: true),
            defaults: nil,
            logger: KamaalLogger(from: TCGCollections.self, holder: holder)
        )
        let binder = try await collections.create(.init(name: "Private binder", kind: .regular, layout: nil)).get()

        let messages = await holder.logs
        #expect(messages.map(\.message) == ["collections.mutation.completed"])
        #expect(messages.first?.fields(includingPrivate: true) == [.init("operation", "create", privacy: .public)])
        #expect(binder.name == "Private binder")
    }

    @Test func `A confirmed missing binder switches to All cards and evicts its saved page`() async throws {
        let context = try await CollectionTestFixtures.selectedContext()
        let binder = try #require(context.collections.selected)
        let scope = CollectionSnapshotCache.Scope(collectionID: binder.id, pageID: CardsTestIDs.secondary)
        context.cards.snapshot.save(context.cards.cards, for: scope)

        await context.collections.collectionDisappeared(binder.id, using: context.cards)

        #expect(context.collections.selectedID == nil)
        #expect(context.cards.selectedCollection == nil)
        #expect(context.cards.snapshot.rows(for: scope) == nil)
        #expect(context.cards.snapshot.selected == nil)
        #expect(!context.cards.cards.isEmpty)
    }

    @Test func `Switching between Binder and List preserves pages slots quantities and gaps`() async throws {
        let context = try await CollectionTestFixtures.selectedContext()
        let cards = context.cards
        let collections = context.collections
        var binder = try #require(collections.selected)
        binder.columns = 1
        binder.rows = 4
        binder.pages = [
            .init(
                id: CardsTestIDs.third,
                slots: [
                    .init(
                        row: 2,
                        column: 1,
                        cardID: PreviewTCGCardsClient.sampleCards[0].id,
                        quantity: 2,
                        id: nil,
                        label: nil,
                        wishlistPrintingKey: nil
                    )
                ]
            ),
            .init(id: CardsTestIDs.secondary, slots: []),
        ]
        #expect(await collections.save(binder, using: cards))
        let saved = try #require(collections.selected)
        collections.setView(.binder, for: saved.id)
        #expect(collections.view(for: saved.id) == .binder)
        collections.setView(.list, for: saved.id)
        #expect(collections.view(for: saved.id) == .list)
        collections.setView(.binder, for: saved.id)
        await collections.reload(using: cards, force: true, loadsList: true)
        let reopened = try #require(collections.selected)
        #expect(collections.view(for: reopened.id) == .binder)
        #expect(reopened.revision == saved.revision)
        #expect(reopened.pages == binder.pages)
        #expect(reopened.columns == binder.columns)
        #expect(reopened.rows == binder.rows)
        #expect(!collections.isWorking)
        collections.clearSession()
        #expect(collections.view(for: saved.id) == .list)
    }

    @Test func `Inserted pages and swapped slot stacks survive saving and reopening`() async throws {
        let context = try await CollectionTestFixtures.selectedContext()
        var binder = try #require(context.collections.selected)
        let firstCard = try #require(context.cards.cards.first)
        let lastCard = try #require(context.cards.cards.last)
        let first = CardsTestIDs.secondary
        let second = CardsTestIDs.third
        binder.pages = [
            .init(
                id: first,
                slots: [
                    .init(
                        row: 1,
                        column: 1,
                        cardID: firstCard.card.id,
                        quantity: 1,
                        id: nil,
                        label: nil,
                        wishlistPrintingKey: nil
                    )
                ]
            ),
            .init(
                id: second,
                slots: [
                    .init(
                        row: 2,
                        column: 2,
                        cardID: lastCard.card.id,
                        quantity: 1,
                        id: nil,
                        label: nil,
                        wishlistPrintingKey: nil
                    )
                ]
            ),
        ]
        #expect(await context.collections.save(binder, using: context.cards))
        let saved = try #require(context.collections.selected)
        let inserted = try #require(
            BinderLayout.insertingEmptyPage(in: saved, beside: second, side: .before, pageID: CardsTestIDs.primary)
        )
        #expect(await context.collections.save(inserted, using: context.cards))
        let withPage = try #require(context.collections.selected)
        let swapped = try #require(
            BinderLayout.movingSlot(
                in: withPage,
                from: .init(pageID: first, row: 1, column: 1),
                to: .init(pageID: second, row: 2, column: 2)
            )
        )
        #expect(await context.collections.save(swapped, using: context.cards))
        await context.collections.select(.allCards, using: context.cards, loadsList: true)
        await context.collections.select(.named(binder.id), using: context.cards, loadsList: true)
        let reopened = try #require(context.collections.selected)
        #expect(reopened.pages == swapped.pages)
        #expect(reopened.pages.map(\.id) == [first, CardsTestIDs.primary, second])
        #expect(reopened.pages[0].slots[0].cardID == lastCard.card.id)
        #expect(reopened.pages[2].slots[0].cardID == firstCard.card.id)
        #expect(reopened.revision == saved.revision + 2)
    }

    @Test func `All cards includes unfiled and named collection entries after switching and reloading`() async throws {
        let context = await CollectionTestFixtures.loadedContext()
        #expect(context.collections.selectedID == nil)
        #expect(context.collections.namedCollections.isEmpty)
        let allIDs = Set(context.cards.cards.map(\.card.id))
        let card = try #require(context.cards.cards.first)
        #expect(
            await context.collections.createAndSelect(
                .init(name: "Favorites", kind: .regular, layout: nil),
                using: context.cards
            )
        )
        let collection = try #require(context.collections.selected)
        var values = CardFormValues(card: card.card)
        values.collectionID = collection.id
        _ = try await context.cards.updateCard(id: card.card.id, values: values, includesTags: false).get()
        #expect(context.cards.cards.map(\.card.id) == [card.card.id])
        await context.collections.select(.allCards, using: context.cards, loadsList: true)
        #expect(Set(context.cards.cards.map(\.card.id)) == allIDs)
        #expect(context.collections.selected == nil)
        await context.collections.reload(using: context.cards, force: true, loadsList: true)
        #expect(context.collections.selectedID == nil)
        #expect(Set(context.cards.cards.map(\.card.id)) == allIDs)
        #expect(context.collections.namedCollections.map(\.id) == [collection.id])
    }

    @Test func `Searching All cards finds a card outside the last opened collection`() async throws {
        let context = try await CollectionTestFixtures.selectedContext()
        let selected = try #require(context.collections.selected)
        let unfiledID = try #require(context.collections.unfiled?.id)
        await context.collections.select(.named(unfiledID), using: context.cards, loadsList: true)
        #expect(context.cards.cards.isEmpty)
        await context.collections.select(.allCards, using: context.cards, loadsList: true)
        let model = TCGCardsListScreenModel(preferences: nil)
        model.filterState.query = "lUfFy"
        await model.load(using: context.cards)
        #expect(!context.cards.cards.isEmpty)
        #expect(context.cards.cards.allSatisfy { $0.card.collectionID == selected.id })
        #expect(context.cards.cards.allSatisfy { $0.card.name.localizedStandardContains("Luffy") })
        #expect(model.toast == nil)
    }

    @Test func `Searching in collection List mode keeps results in the selected collection`() async throws {
        let context = try await CollectionTestFixtures.selectedContext()
        let collection = try #require(context.collections.selected)
        context.collections.setView(.list, for: collection.id)
        let model = TCGCardsListScreenModel(preferences: nil)

        model.filterState.query = " Luffy "
        await model.load(using: context.cards)

        let match = try #require(context.cards.cards.first)
        #expect(context.cards.cards.count == 1)
        #expect(match.card.collectionID == collection.id)
        #expect(match.card.matchesSearch("Luffy"))
        #expect(context.cards.matchesListFilters(model.filters))

        model.filterState.query = "Pikachu"
        #expect(!context.cards.matchesListFilters(model.filters))
        #expect(context.collections.view(for: collection.id) == .list)
    }

    @Test func `Adding from All cards defaults to Unfiled without dirtying the form`() {
        let model = TCGCardFormScreenModel(mode: .add(CardsTestIDs.addPrinting), initialValues: nil)
        model.configureCollection(currentID: nil, unfiledID: CardsTestIDs.unfiledCollection)
        #expect(model.values.collectionID == CardsTestIDs.unfiledCollection)
        #expect(!model.hasUnsavedChanges)
    }

    @Test func `Choosing the default collection does not dirty an untouched card form`() {
        let model = TCGCardFormScreenModel(mode: .add(CardsTestIDs.addPrinting), initialValues: nil)
        model.configureCollection(
            currentID: CardsTestIDs.favoritesCollection,
            unfiledID: CardsTestIDs.unfiledCollection
        )
        #expect(model.values.collectionID == CardsTestIDs.favoritesCollection)
        #expect(!model.hasUnsavedChanges)
        model.values.collectionID = CardsTestIDs.unfiledCollection
        #expect(model.hasUnsavedChanges)
    }

}
