import SwiftUI
import TCGCardsCore
import TCGCollectionsCore
import TCGDesignSystem
import TCGListCore
import TCGSnapshotTesting
import TCGTestUtils
import TCGUtils
import Testing

@testable import TCGCards
@testable import TCGClient

@Suite("TCG Collections Snapshot Tests", .tags(.snapshot))
@MainActor
struct TCGCollectionsSnapshotTests {
    @Test func `Centers the collection loading indicator`() async {
        let cards = TCGCards(
            client: .preview(cardsOutcome: .empty),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )

        await assertCollectionSnapshot(testName: #function) {
            TCGCollectionsScreen()
                .environment(cards)
                .background(.background)
        }
    }

    @Test func `Renders binder artwork filling small and large slots`() async throws {
        let context = await CollectionTestFixtures.loadedContext()
        let card = try #require(context.cards.cards.first)
        let position = BinderPosition(pageID: CardsTestIDs.secondary, row: 1, column: 1)
        let slot = BinderSlot(
            row: 1,
            column: 1,
            cardID: card.card.id,
            quantity: 2,
            id: nil,
            label: nil,
            wishlistPrintingKey: nil
        )
        await assertCollectionSnapshot(testName: #function) {
            HStack(alignment: .top) {
                ForEach([80.0, 160.0], id: \.self) { width in
                    BinderSlotView(
                        content: .init(position: position, slot: slot, card: card, width: width, wishlist: nil),
                        arrangement: nil,
                        select: {}
                    )
                }
            }
            .padding()
        }
    }

    @Test func `Renders binder card choices with artwork and the selected card`() async throws {
        let context = await CollectionTestFixtures.loadedContext()
        let first = try #require(context.cards.cards.first)
        #expect(context.cards.cards.count == 2)
        await assertCollectionSnapshot(testName: #function) {
            NavigationStack {
                BinderCardPicker(
                    content: .init(data: .init(items: context.cards.cards), selection: first.card.id),
                    actions: .init(choose: { _ in }, addMore: {})
                )
            }
        }
    }

    @Test func `Renders an empty binder card chooser`() async {
        await assertCollectionSnapshot(testName: #function) {
            NavigationStack {
                BinderCardPicker(
                    content: .init(data: .init(items: []), selection: nil),
                    actions: .init(choose: { _ in }, addMore: {})
                )
            }
        }
    }

    @Test func `Renders a failed later binder card page without hiding choices`() async throws {
        let context = await CollectionTestFixtures.loadedContext()
        let first = try #require(context.cards.cards.first)
        await assertCollectionSnapshot(testName: #function) {
            NavigationStack {
                BinderCardPicker(
                    content: .init(
                        data: .init(
                            session: TCGCollectionListSession(rows: [first], identity: \.card.id),
                            pagination: .init(
                                status: .init(
                                    hasContinuation: true,
                                    isLoading: false,
                                    errorDescription: TCGCardsOperationError.serverUnavailable.errorDescription,
                                    failureTitle: nil
                                ),
                                nextPage: { nil },
                                loadMore: {}
                            )
                        ),
                        selection: nil
                    ),
                    actions: .init(choose: { _ in })
                )
            }
        }
    }

    @Test func `Renders empty slot choices directly with Add more`() async throws {
        let context = try await CollectionTestFixtures.emptyBinderContext()
        let collection = try #require(context.collections.selected)
        let model = BinderSlotEditorModel(
            collection: collection,
            position: .init(pageID: CardsTestIDs.secondary, row: 1, column: 2),
            card: nil
        )
        await model.load(using: context.cards, collections: context.collections)
        #expect(model.screen == .collectionCards)
        await assertCollectionSnapshot(testName: #function) {
            BinderSlotEditor(model: model, collections: context.collections, onSaved: {})
                .environment(context.cards)
        }
    }

    @Test func `Renders unfiled card choices with a way back`() async throws {
        let context = try await CollectionTestFixtures.emptyBinderContext()
        let collection = try #require(context.collections.selected)
        let model = BinderSlotEditorModel(
            collection: collection,
            position: .init(pageID: CardsTestIDs.secondary, row: 1, column: 2),
            card: nil
        )
        await model.showCards(unfiled: true, using: context.cards, collections: context.collections)
        #expect(model.availableCards.count == 2)
        await assertCollectionSnapshot(testName: #function) {
            BinderSlotEditor(model: model, collections: context.collections, onSaved: {})
                .environment(context.cards)
        }
    }

    @Test func `Renders unfiled selection copy confirmation before saving`() async throws {
        let context = try await CollectionTestFixtures.emptyBinderContext()
        let collection = try #require(context.collections.selected)
        let model = BinderSlotEditorModel(
            collection: collection,
            position: .init(pageID: CardsTestIDs.secondary, row: 1, column: 2),
            card: nil
        )
        await model.showCards(unfiled: true, using: context.cards, collections: context.collections)
        let card = try #require(model.availableCards.first)
        model.choose(card)
        #expect(model.canSave)
        await assertCollectionSnapshot(testName: #function) {
            BinderSlotEditor(model: model, collections: context.collections, onSaved: {})
                .environment(context.cards)
        }
    }

    @Test func `Renders a retry when slot card loading fails`() async {
        let client = TCGClient.preview(cardsOutcome: .serverUnavailable)
        let cards = TCGCards(
            client: client,
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let collections = TCGCollections(
            client: client,
            defaults: nil,
            logger: TCGLogging.logger(from: TCGCollections.self)
        )
        let collection = CollectionTestFixtures.binder(columns: 3, rows: 3)
        let model = BinderSlotEditorModel(
            collection: collection,
            position: .init(pageID: CardsTestIDs.secondary, row: 1, column: 2),
            card: nil
        )
        await model.load(using: cards, collections: collections)
        #expect(model.error != nil)
        await assertCollectionSnapshot(testName: #function) {
            BinderSlotEditor(model: model, collections: collections, onSaved: {}).environment(cards)
        }
    }

    @Test func `Renders collection creation alongside a searched card draft`() async {
        let context = await CollectionTestFixtures.loadedContext()
        let model = TCGCardFormScreenModel(
            mode: .add(PreviewTCGPricingClient.samplePricedCards[0]),
            initialValues: nil
        )
        #expect(model.canChooseCollection)
        await assertCollectionSnapshot(testName: #function) {
            TCGCardFormScreen(model: model)
                .environment(context.cards)
                .environment(\.tcgCollections, context.collections)
        }
    }

    @Test func `Renders new collection naming without leaving the card draft`() async {
        let context = await CollectionTestFixtures.loadedContext()
        let model = TCGCardFormScreenModel(mode: .add(CardsTestIDs.addPrinting), initialValues: nil)
        #expect(context.collections.collections.count == 1)
        await assertCollectionSnapshot(testName: #function) {
            NewCollectionScreen(allowsDisplays: false) { payload in
                await model.createCollection(name: payload.name, using: context.collections)
            }
        }
    }

    @Test func `Renders the collection switcher and desktop sidebar`() async {
        let context = await CollectionTestFixtures.loadedContext()
        let cards = context.cards
        let collections = context.collections
        #expect(collections.collections.count == 1)
        await assertCollectionSnapshot(testName: #function) {
            TCGCollectionsScreen().environment(cards).environment(\.tcgCollections, collections)
        }
    }

    #if os(iOS)
        @Test func `Renders the Wishlist switcher while a named collection is selected`() async throws {
            let context = try await CollectionTestFixtures.selectedContext()
            #expect(context.collections.selected?.name == "Favorites")
            await context.collections.select(.system(.wishlist), using: context.cards, loadsList: true)
            #expect(context.collections.destination == .system(.wishlist))

            await assertCollectionSnapshot(testName: #function) {
                CollectionSwitcher(
                    collections: context.collections,
                    actions: .init(create: {}, rename: { _ in }, delete: {}, editLayout: {}),
                    systemCollections: [.allCards, .wishlist]
                )
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(uiColor: .systemBackground))
                .environment(context.cards)
            }
        }
    #endif

    @Test func `Renders page creation in a binder without pages while browsing`() async {
        let collection = CollectionTestFixtures.collection(columns: 3, rows: 3, pages: [])
        #expect(collection.pages.isEmpty)
        await assertCollectionSnapshot(testName: #function) {
            NavigationStack { TCGBinderScreen(collection: collection) }
                .environment(
                    TCGCards(
                        client: .preview(hasValidCredentials: false),
                        snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                        now: { .now },
                        logger: TCGLogging.logger(from: TCGCards.self)
                    )
                )
        }
    }

    @Test func `Renders a two by two binder adapting to the available width`() async {
        let collection = CollectionTestFixtures.collection(
            columns: 2,
            rows: 2,
            pages: [.init(id: CardsTestIDs.secondary, slots: []), .init(id: CardsTestIDs.third, slots: [])]
        )
        #expect(collection.pages.count == 2)
        await assertCollectionSnapshot(testName: #function) {
            NavigationStack { TCGBinderScreen(collection: collection) }
                .environment(
                    TCGCards(
                        client: .preview(hasValidCredentials: false),
                        snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                        now: { .now },
                        logger: TCGLogging.logger(from: TCGCards.self)
                    )
                )
        }
    }

    @Test func `Renders a custom one column four row empty binder`() async {
        let collection = CollectionTestFixtures.binder(columns: 1, rows: 4)
        #expect(collection.columns * collection.rows == 4)
        await assertCollectionSnapshot(testName: #function) {
            NavigationStack { TCGBinderScreen(collection: collection) }
                .environment(
                    TCGCards(
                        client: .preview(hasValidCredentials: false),
                        snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                        now: { .now },
                        logger: TCGLogging.logger(from: TCGCards.self)
                    )
                )
        }
    }

    @Test func `Renders a wide four column one row empty binder`() async {
        let collection = CollectionTestFixtures.binder(columns: 4, rows: 1)
        #expect(collection.pages.count == 1)
        await assertCollectionSnapshot(testName: #function) {
            NavigationStack { TCGBinderScreen(collection: collection) }
                .environment(
                    TCGCards(
                        client: .preview(hasValidCredentials: false),
                        snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                        now: { .now },
                        logger: TCGLogging.logger(from: TCGCards.self)
                    )
                )
        }
    }

    @Test func `Renders binder editing controls without filters`() async {
        let collection = CollectionTestFixtures.binder(columns: 3, rows: 3)
        #expect(collection.pages.count == 1)
        await assertCollectionSnapshot(testName: #function) {
            NavigationStack { TCGBinderScreen(collection: collection) }
                .environment(
                    TCGCards(
                        client: .preview(hasValidCredentials: false),
                        snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                        now: { .now },
                        logger: TCGLogging.logger(from: TCGCards.self)
                    )
                )
                .environment(\.isEditingCollection, true)
        }
    }

    @Test func `Renders read only binder pages without mutation controls`() async {
        let collection = CollectionTestFixtures.binder(columns: 2, rows: 2)
        let cards = TCGCards(
            client: .preview(hasValidCredentials: false),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        cards.useDownloadedCards([])
        #expect(cards.isReadOnly)
        await assertCollectionSnapshot(testName: #function) {
            NavigationStack { TCGBinderScreen(collection: collection) }.environment(cards)
        }
    }

    @Test func `Renders view and editing controls above the binder spread without search`() async throws {
        let context = try await CollectionTestFixtures.emptyBinderContext()
        let collection = try #require(context.collections.selected)
        context.collections.setView(.binder, for: collection.id)
        let model = TCGCardsListScreenModel(preferences: nil)
        model.filterState.query = "Luffy"
        #expect(context.cards.isShowingBinder)

        await assertCollectionSnapshot(testName: #function) {
            NavigationStack {
                TCGCardsListScreen(
                    model: model,
                    hidesScrollBackground: true,
                    binder: collection,
                    extraControls: CollectionListControls(
                        collection: collection,
                        collections: context.collections,
                        isEditing: true,
                        editLayout: {}
                    )
                )
            }
            .environment(context.cards)
        }
    }

    @Test func `Renders search and view controls with filtered collection list results`() async throws {
        let context = try await CollectionTestFixtures.selectedContext()
        let collection = try #require(context.collections.selected)
        context.collections.setView(.list, for: collection.id)
        let model = TCGCardsListScreenModel(preferences: nil)
        model.filterState.game = .onePiece
        await model.load(using: context.cards)
        #expect(context.cards.cards.map(\.card.name) == ["Monkey D. Luffy"])

        await assertCollectionSnapshot(testName: #function) {
            NavigationStack {
                TCGCardsListScreen(
                    model: model,
                    hidesScrollBackground: true,
                    binder: nil,
                    extraControls: CollectionListControls(
                        collection: collection,
                        collections: context.collections,
                        isEditing: false,
                        editLayout: {}
                    )
                )
            }
            .environment(context.cards)
        }
    }

    @Test func `Renders a selected collection in list mode`() async throws {
        let context = try await CollectionTestFixtures.selectedContext()
        let collection = try #require(context.collections.selected)
        context.collections.setView(.list, for: collection.id)
        try #require(!context.cards.cards.isEmpty)

        await assertCollectionSnapshot(testName: #function) {
            TCGCollectionsScreen()
                .environment(context.cards)
                .environment(\.tcgCollections, context.collections)
        }
    }

    @Test func `Renders explicit collection edit mode`() async throws {
        let context = try await CollectionTestFixtures.selectedContext()
        #expect(context.collections.selected != nil)
        await assertCollectionSnapshot(testName: #function) {
            NavigationStack {
                CollectionContentView(
                    collections: context.collections,
                    actions: .init(create: {}, rename: { _ in }, delete: {}, editLayout: {}),
                    isEditing: .constant(true),
                    systemCollections: [.allCards]
                )
            }
            .environment(context.cards)
            .environment(\.tcgCollections, context.collections)
            .environment(\.isEditingCollection, true)
        }
    }

    @Test func `Renders page dimension inputs and shortcuts`() async {
        let client = TCGClient.preview(hasValidCredentials: false)
        let collection = CollectionTestFixtures.collection(columns: 1, rows: 4, pages: [])
        #expect(collection.rows == 4)
        await assertCollectionSnapshot(testName: #function) {
            BinderLayoutEditor(
                collection: collection,
                collections: TCGCollections(
                    client: client,
                    defaults: nil,
                    logger: TCGLogging.logger(from: TCGCollections.self)
                )
            )
            .environment(
                TCGCards(
                    client: client,
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test func `Renders collection export selection`() async {
        let context = await CollectionTestFixtures.loadedContext()
        let cards = context.cards
        let collections = context.collections
        #expect(await collections.createAndSelect(.init(name: "Favorites", kind: .regular, layout: nil), using: cards))
        await assertCollectionSnapshot(testName: #function) {
            CollectionExportScreen(collections: collections)
        }
    }

    @Test func `Renders split quantity slot editing`() async throws {
        let context = try await CollectionTestFixtures.selectedContext()
        let cards = context.cards
        let collections = context.collections
        let page = BinderPage(
            id: CardsTestIDs.secondary,
            slots: [
                .init(
                    row: 1,
                    column: 1,
                    cardID: PreviewTCGCardsClient.sampleCards[0].id,
                    quantity: 2,
                    id: nil,
                    label: nil,
                    wishlistPrintingKey: nil
                )
            ]
        )
        var collection = try #require(context.collections.selected)
        collection.pages = [page]
        #expect(collection.allocatedCopies(of: PreviewTCGCardsClient.sampleCards[0].id) == 2)
        await assertCollectionSnapshot(testName: #function) {
            BinderSlotEditor(
                model: .init(
                    collection: collection,
                    position: .init(pageID: page.id, row: 1, column: 1),
                    card: context.cards.cards.first
                ),
                collections: collections,
                onSaved: {}
            )
            .environment(\.isEditingCollection, true)
            .environment(cards)
        }
    }

    @Test func `Renders complete backup review`() async {
        let client = TCGClient.preview(hasValidCredentials: false)
        let collection = CollectionTestFixtures.collection(
            columns: 1,
            rows: 4,
            pages: [
                .init(
                    id: CardsTestIDs.third,
                    slots: []
                )
            ]
        )
        let backup = CollectionBackup(version: 1, collections: [collection], cards: [], wishlist: nil)
        #expect(backup.collections.count == 1)
        await assertCollectionSnapshot(testName: #function) {
            CollectionImportScreen(
                backup: backup,
                collections: TCGCollections(
                    client: client,
                    defaults: nil,
                    logger: TCGLogging.logger(from: TCGCollections.self)
                )
            )
            .environment(
                TCGCards(
                    client: client,
                    snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGCards.self)
                )
            )
        }
    }

    @Test func `Renders a diamond display with owned planned labelled and empty slots`() async throws {
        let context = await CollectionTestFixtures.loadedContext()
        let card = try #require(context.cards.cards.first)
        let draft = DisplayLayoutDraft(shape: .diamond)
        let planned = WishlistSlotPreview(
            key: "palkia",
            name: "Origin Forme Palkia VSTAR",
            imageURL: card.imageURL,
            ownedIn: nil
        )
        let slots = [
            BinderSlot(
                row: 1,
                column: 2,
                cardID: card.card.id,
                quantity: 0,
                id: nil,
                label: nil,
                wishlistPrintingKey: nil
            ),
            BinderSlot(
                row: 2,
                column: 1,
                cardID: nil,
                quantity: 0,
                id: nil,
                label: nil,
                wishlistPrintingKey: planned.key
            ),
            BinderSlot(row: 2, column: 3, cardID: nil, quantity: 0, id: nil, label: "Dialga", wishlistPrintingKey: nil),
            BinderSlot(row: 3, column: 2, cardID: nil, quantity: 0, id: nil, label: nil, wishlistPrintingKey: nil),
        ]
        let collection = CollectionTestFixtures.collection(
            columns: draft.columns,
            rows: draft.rows,
            pages: [.init(id: draft.page.id, slots: slots)]
        )
        await assertCollectionSnapshot(testName: #function) {
            NavigationStack {
                CollectionDisplayGrid(
                    collection: collection,
                    pageID: draft.page.id,
                    slots: slots,
                    ownedCards: [card],
                    wishlistCards: [planned],
                    select: { _ in }
                )
                .navigationTitle("VSTAR")
            }
        }
    }

    private func assertCollectionSnapshot<Screen: View>(testName: String, @ViewBuilder screen: () -> Screen) async {
        await assertScreenSnapshot(testName: testName, fileID: #fileID, file: #filePath, line: #line, column: #column) {
            screen().cardImageLoader(PreviewCardImageLoader(outcome: .success)).tint(.blue)
        }
    }

}
