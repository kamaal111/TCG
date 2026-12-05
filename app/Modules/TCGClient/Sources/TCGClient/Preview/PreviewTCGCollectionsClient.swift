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
            pages: []
        )
    ]

    func list() -> Result<[CardCollectionSummary], CollectionsError> { .success(collections.map(\.summary)) }

    func get(id: UUID) -> Result<CardBinderCollection, CollectionsError> {
        guard let collection = collections.first(where: { $0.id == id }) else { return .failure(.notFound) }
        return .success(collection)
    }

    func create(name: String) -> Result<CardBinderCollection, CollectionsError> {
        let collection = CardBinderCollection(
            id: UUID(),
            name: name,
            isUnfiled: false,
            columns: PreviewTCGCollectionsClient.defaultBinderColumns,
            rows: PreviewTCGCollectionsClient.defaultBinderRows,
            revision: 0,
            pages: []
        )
        collections.append(collection)
        return .success(collection)
    }

    func createDisplay(name: String, columns: Int, rows: Int, page: BinderPage)
        -> Result<CardBinderCollection, CollectionsError>
    {
        let collection = CardBinderCollection(
            id: UUID(),
            name: name,
            isUnfiled: false,
            columns: columns,
            rows: rows,
            revision: 0,
            pages: [page],
            kind: .display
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
        if collection.isDisplay || slot.cardID != nil || slot.wishlistPrintingKey != nil || slot.label != nil {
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
        return .success(.init(cards: [], slots: page.slots, wishlist: []))
    }

    func export(ids: [UUID]?) -> Result<CollectionBackup, CollectionsError> {
        .success(
            .init(
                version: CollectionBackup.currentVersion,
                collections: collections.filter { ids?.contains($0.id) ?? true },
                cards: []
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
