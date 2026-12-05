import Foundation

actor PreviewTCGCollectionsClient: TCGCollectionsClient {
    private let cards: PreviewTCGCardsClient

    init(cards: PreviewTCGCardsClient) {
        self.cards = cards
    }

    private static let defaultBinderColumns = 3
    private static let defaultBinderRows = 3

    static let unfiledID = UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 0, 1))
    private var collections = [
        CardBinderCollection(
            id: unfiledID,
            name: "Unfiled",
            isUnfiled: true,
            columns: PreviewTCGCollectionsClient.defaultBinderColumns,
            rows: PreviewTCGCollectionsClient.defaultBinderRows,
            revision: 0,
            pages: [],
            kind: .regular,
            dependencyOnly: nil,
            wishlistPreviews: nil
        )
    ]

    func list() -> Result<[CardCollectionSummary], CollectionsError> { .success(collections.map(\.summary)) }

    func get(id: UUID, includeLayout: Bool) -> Result<CollectionRead, CollectionsError> {
        guard var collection = collections.first(where: { $0.id == id }) else { return .failure(.notFound) }
        if includeLayout {
            return .success(CollectionRead(collection: collection, initialPage: nil))
        }
        let initialPage = collection.kind.layoutStyle == .display ? collection.pages.first.map(pageDetails) : nil
        collection.pages = collection.pages.map { BinderPage(id: $0.id, slots: []) }
        return .success(CollectionRead(collection: collection, initialPage: initialPage))
    }

    func create(_ payload: CreateCollectionPayload) -> Result<CardBinderCollection, CollectionsError> {
        let collection = CardBinderCollection(
            id: UUID(),
            name: payload.name,
            isUnfiled: false,
            columns: payload.layout?.columns ?? Self.defaultBinderColumns,
            rows: payload.layout?.rows ?? Self.defaultBinderRows,
            revision: 0,
            pages: payload.layout?.pages ?? [],
            kind: payload.kind,
            dependencyOnly: nil,
            wishlistPreviews: nil
        )
        collections.append(collection)
        return .success(collection)
    }

    func saveSlot(collectionID: UUID, pageID: UUID, revision: Int, slot: BinderSlot)
        -> Result<CardBinderCollection, CollectionsError>
    {
        guard var collection = collections.first(where: { $0.id == collectionID }),
            let page = collection.pages.firstIndex(where: { $0.id == pageID })
        else { return .failure(.notFound) }
        guard revision == collection.revision else { return .failure(.conflict) }
        collection.pages[page].slots.removeAll { $0.row == slot.row && $0.column == slot.column }
        if collection.kind.layoutStyle == .display || slot.cardID != nil || slot.wishlistPrintingKey != nil
            || slot.label != nil
        {
            collection.pages[page].slots.append(slot)
        }
        return save(collection)
    }

    func update(_ collection: CardBinderCollection) -> Result<CardBinderCollection, CollectionsError> {
        save(collection)
    }

    func save(_ collection: CardBinderCollection) -> Result<CardBinderCollection, CollectionsError> {
        save(SaveBinderLayoutPayload(collection: collection, moveFromUnfiledCardID: nil))
    }

    func save(_ payload: SaveBinderLayoutPayload) -> Result<CardBinderCollection, CollectionsError> {
        let collection = payload.collection
        guard let index = collections.firstIndex(where: { $0.id == collection.id }) else { return .failure(.notFound) }
        guard collection.revision == collections[index].revision else { return .failure(.conflict) }
        if let id = payload.moveFromUnfiledCardID {
            guard !collection.isUnfiled else { return .failure(.conflict) }
            guard collection.pages.contains(where: { $0.slots.contains(where: { $0.cardID == id }) }) else {
                return .failure(.conflict)
            }
            switch cards.moveFromUnfiled(id: id, to: collection.id) {
            case .failure(let error): return .failure(error)
            case .success: break
            }
            if let unfiledIndex = collections.firstIndex(where: \.isUnfiled) {
                collections[unfiledIndex].revision += 1
                for pageIndex in collections[unfiledIndex].pages.indices {
                    collections[unfiledIndex].pages[pageIndex].slots.removeAll { $0.cardID == id }
                }
            }
        }
        var updated = collection
        updated.revision += 1
        collections[index] = updated
        return .success(updated)
    }

    func delete(id: UUID) -> Result<Void, CollectionsError> {
        guard collections.contains(where: { $0.id == id && !$0.isUnfiled }) else { return .failure(.notFound) }
        collections.removeAll { $0.id == id }
        return .success(())
    }

    func page(collectionID: UUID, pageID: UUID) -> Result<BinderPageCards, CollectionsError> {
        guard let page = collections.first(where: { $0.id == collectionID })?.pages.first(where: { $0.id == pageID })
        else { return .failure(.notFound) }
        return .success(pageDetails(page))
    }

    private func pageDetails(_ page: BinderPage) -> BinderPageCards {
        BinderPageCards(cards: [], slots: page.slots, wishlist: [])
    }

    func export(ids: [UUID]?) -> Result<CollectionBackup, CollectionsError> {
        .success(
            .init(
                version: CollectionBackup.currentVersion,
                collections: collections.filter { ids?.contains($0.id) ?? true },
                cards: [],
                wishlist: nil
            )
        )
    }

    func preview(_ backup: CollectionBackup) -> Result<CollectionBackupPreview, CollectionsError> {
        .success(
            .init(
                newCollectionCount: backup.collections.count,
                updatedCollectionCount: 0,
                newCardCount: backup.cards.count,
                updatedCardCount: 0,
                movedCardCount: 0
            )
        )
    }

    func importBackup(_ backup: CollectionBackup) -> Result<ImportCollectionBackupResult, CollectionsError> {
        .failure(.unavailable)
    }
}
