import Foundation

enum CollectionMapper {
    static func makeSummary(
        _ collection: Components.Schemas.CardCollectionSummary
    ) -> Result<CardCollectionSummary, UUIDCodingError> {
        UUIDCoding.decode(collection.id)
            .map { id in
                CardCollectionSummary(
                    id: id,
                    name: collection.name,
                    isUnfiled: collection.isUnfiled,
                    revision: collection.revision,
                    kind: makeKind(collection.kind),
                    dependencyOnly: collection.dependencyOnly
                )
            }
    }

    static func makeCollection(
        _ collection: Components.Schemas.CardCollection
    ) -> Result<CardBinderCollection, UUIDCodingError> {
        makeSummary(collection.value1)
            .flatMap { summary in
                ResultMapping.map(collection.value2.pages, transform: makePage)
                    .map { pages in
                        CardBinderCollection(
                            id: summary.id,
                            name: summary.name,
                            isUnfiled: summary.isUnfiled,
                            columns: collection.value2.columns,
                            rows: collection.value2.rows,
                            revision: summary.revision,
                            pages: pages,
                            kind: summary.kind,
                            dependencyOnly: summary.dependencyOnly,
                            wishlistPreviews: collection.value2.wishlistPreviews?.map(makeWishlistPreview)
                        )
                    }
            }
    }

    static func makeBinderPage(_ page: Components.Schemas.BinderPageCards) -> Result<BinderPageCards, UUIDCodingError> {
        let wishlist = (page.wishlist ?? []).map(makeWishlistPreview)
        let slots = ResultMapping.map(page.slots ?? [], transform: makeSlot)
        let cards = CardMapper.makeOwnedDetails(page.cards)
        return cards.flatMap { cards in
            slots.map { BinderPageCards(cards: cards, slots: page.slots == nil ? nil : $0, wishlist: wishlist) }
        }
    }

    static func makeCollectionRead(_ read: Components.Schemas.CollectionRead) -> Result<CollectionRead, UUIDCodingError>
    {
        makeCollection(read.value1)
            .flatMap { collection in
                guard let page = read.value2.initialPage else {
                    return .success(CollectionRead(collection: collection, initialPage: nil))
                }
                return makeBinderPage(page).map { CollectionRead(collection: collection, initialPage: $0) }
            }
    }

    private static func makeWishlistPreview(_ preview: Components.Schemas.WishlistSlotPreview) -> WishlistSlotPreview {
        .init(
            key: preview.key,
            name: preview.name,
            imageURL: preview.imageUrl.flatMap(URL.init(string:)),
            ownedIn: preview.ownedIn
        )
    }

    static func makeOfflineRecords(_ records: Components.Schemas.OfflineCollectionRecords) throws
        -> OfflineCollectionRecords
    {
        try OfflineCollectionRecords(
            cards: records.cards.map { record in
                let identifiers = record.value2.searchIdentifiers?.map {
                    CardSearchIdentifier(
                        setIDs: Set($0.setIds),
                        collectorNumber: $0.collectorNumber,
                        printedNumber: $0.printedNumber
                    )
                }
                return try CardMapper.makeCardWithPrice(record.value1, searchIdentifiers: identifiers).get()
            },
            collections: records.collections.map { try makeCollection($0).get() }
        )
    }

    static func makeLayout(_ payload: SaveBinderLayoutPayload) -> Components.Schemas.SaveBinderLayout {
        .init(
            value1: makeGeneratedLayout(payload.collection),
            value2: .init(
                revision: payload.collection.revision,
                moveFromUnfiledCardId: payload.moveFromUnfiledCardID.map(UUIDCoding.encode)
            )
        )
    }

    static func makeCreateCollection(_ payload: CreateCollectionPayload) -> Components.Schemas.CreateCollection {
        .init(
            name: payload.name,
            kind: makeGeneratedKind(payload.kind),
            layout: payload.layout.map {
                .init(columns: $0.columns, rows: $0.rows, pages: $0.pages.map(makeGeneratedPage))
            }
        )
    }

    static func makeBackup(
        _ backup: Components.Schemas.CollectionBackup
    ) -> Result<CollectionBackup, CollectionsError> {
        guard let version = Int(exactly: backup.version) else { return .failure(.unavailable) }
        return ResultMapping.map(backup.collections, transform: makeCollection)
            .flatMap { collections in
                ResultMapping.map(backup.cards, transform: makeCard)
                    .map { cards in
                        CollectionBackup(
                            version: version,
                            collections: collections,
                            cards: cards,
                            wishlist: backup.wishlist?.map(makeWishlistPrinting)
                        )
                    }
            }
            .mapError { _ in .unavailable }
    }

    static func makeGeneratedBackup(
        _ backup: CollectionBackup
    ) -> Result<Components.Schemas.ImportCollectionBackup, CollectionsError> {
        ResultMapping.map(backup.cards) { card -> Result<Components.Schemas.CollectionBackupCard, CollectionsError> in
            guard let collectionID = card.collectionID else { return .failure(.unavailable) }
            return .success(
                .init(
                    value1: CardMapper.makeGeneratedImportCard(card),
                    value2: .init(collectionId: UUIDCoding.encode(collectionID))
                )
            )
        }
        .map { cards in
            .init(
                version: Double(backup.version),
                wishlist: backup.wishlist?.map(makeGeneratedWishlistPrinting),
                collections: backup.collections.map(makeGeneratedCollection),
                cards: cards
            )
        }
    }

    private static func makePage(_ page: Components.Schemas.BinderPage) -> Result<BinderPage, UUIDCodingError> {
        let pageID = UUIDCoding.decode(page.id)
        return pageID.flatMap { id in
            ResultMapping.map(page.slots, transform: makeSlot)
                .map { BinderPage(id: id, slots: $0) }
        }
    }

    private static func makeSlot(_ slot: Components.Schemas.BinderSlot) -> Result<BinderSlot, UUIDCodingError> {
        let id = slot.id.map { UUIDCoding.decode($0).map(Optional.some) } ?? .success(nil)
        let card = slot.cardId.map { UUIDCoding.decode($0).map(Optional.some) } ?? .success(nil)
        return id.flatMap { slotID in
            card.map { cardID in
                BinderSlot(
                    row: slot.row,
                    column: slot.column,
                    cardID: cardID,
                    quantity: slot.quantity,
                    id: slotID,
                    label: slot.label,
                    wishlistPrintingKey: slot.wishlistPrintingKey
                )
            }
        }
    }

    static func makeGeneratedSlot(_ slot: BinderSlot) -> Components.Schemas.BinderSlot {
        .init(
            id: slot.id.map(UUIDCoding.encode),
            row: slot.row,
            column: slot.column,
            cardId: slot.cardID.map(UUIDCoding.encode),
            label: slot.label,
            wishlistPrintingKey: slot.wishlistPrintingKey,
            quantity: slot.quantity
        )
    }

    private static func makeGeneratedPage(_ page: BinderPage) -> Components.Schemas.BinderPage {
        .init(id: UUIDCoding.encode(page.id), slots: page.slots.map(makeGeneratedSlot))
    }

    private static func makeGeneratedCollection(_ collection: CardBinderCollection) -> Components.Schemas.CardCollection
    {
        .init(
            value1: .init(
                id: UUIDCoding.encode(collection.id),
                name: collection.name,
                isUnfiled: collection.isUnfiled,
                kind: makeGeneratedKind(collection.kind),
                dependencyOnly: collection.dependencyOnly,
                revision: collection.revision
            ),
            value2: makeGeneratedLayout(collection)
        )
    }

    static func makeGeneratedLayout(_ collection: CardBinderCollection) -> Components.Schemas.BinderLayout {
        .init(
            columns: collection.columns,
            rows: collection.rows,
            pages: collection.pages.map(makeGeneratedPage)
        )
    }

    private static func makeKind(_ kind: Components.Schemas.CollectionKind) -> CollectionKind {
        switch kind {
        case .regular: .regular
        case .display: .display
        }
    }

    private static func makeGeneratedKind(_ kind: CollectionKind) -> Components.Schemas.CollectionKind {
        switch kind {
        case .regular: .regular
        case .display: .display
        }
    }

    private static func makeWishlistPrinting(
        _ printing: Components.Schemas.CollectionBackupWishlistPrinting
    ) -> CollectionBackupWishlistPrinting {
        let game: ClientCardGame =
            switch printing.game {
            case .pokemon: .pokemon
            case .onePiece: .onePiece
            }
        return .init(
            id: printing.id,
            game: game,
            name: printing.name,
            setName: printing.setName,
            cardNumber: printing.cardNumber,
            variantName: printing.variantName,
            illustrator: printing.illustrator,
            englishSearchAlias: printing.englishSearchAlias,
            rarity: printing.rarity,
            pricedOn: printing.pricedOn,
            fetchedAt: printing.fetchedAt,
            printingKey: printing.printingKey,
            catalogPrinting: printing.catalogPrinting.map(CatalogPrintingReference.fromGenerated),
            originImageURL: printing.originImageUrl
        )
    }

    private static func makeGeneratedWishlistPrinting(
        _ printing: CollectionBackupWishlistPrinting
    ) -> Components.Schemas.CollectionBackupWishlistPrinting {
        let game: Components.Schemas.CollectionBackupWishlistPrinting.GamePayload =
            switch printing.game {
            case .pokemon: .pokemon
            case .onePiece: .onePiece
            }
        return .init(
            id: printing.id,
            catalogPrinting: printing.catalogPrinting?.generated,
            game: game,
            name: printing.name,
            setName: printing.setName,
            cardNumber: printing.cardNumber,
            variantName: printing.variantName,
            illustrator: printing.illustrator,
            englishSearchAlias: printing.englishSearchAlias,
            rarity: printing.rarity,
            pricedOn: printing.pricedOn,
            fetchedAt: printing.fetchedAt,
            printingKey: printing.printingKey,
            originImageUrl: printing.originImageURL
        )
    }

    private static func makeCard(
        _ card: Components.Schemas.CollectionBackupCard
    ) -> Result<ImportCardPayload, UUIDCodingError> {
        UUIDCoding.decode(card.value1.id)
            .flatMap { id in
                UUIDCoding.decode(card.value2.collectionId)
                    .flatMap { collectionID in
                        ResultMapping.map(card.value1.purchases, transform: makePurchase)
                            .map { purchases in
                                ImportCardPayload(
                                    id: id,
                                    collectionID: collectionID,
                                    game: makeGame(card.value1.game),
                                    name: card.value1.name,
                                    setName: card.value1.setName,
                                    cardNumber: card.value1.cardNumber,
                                    notes: card.value1.notes,
                                    createdAt: card.value1.createdAt,
                                    updatedAt: card.value1.updatedAt,
                                    purchases: purchases,
                                    tags: card.value1.tags?.map {
                                        NewCardTag(name: $0.name, colorHex: $0.colorHex)
                                    }
                                )
                            }
                    }
            }
    }

    private static func makePurchase(
        _ purchase: Components.Schemas.ImportedCardPurchase
    ) -> Result<ImportPurchasePayload, UUIDCodingError> {
        UUIDCoding.decode(purchase.id)
            .map { id in
                ImportPurchasePayload(
                    id: id,
                    condition: makeCondition(purchase.condition),
                    quantity: purchase.quantity,
                    purchasePrice: purchase.purchasePrice,
                    currency: purchase.currency.flatMap(PricedCardMapper.makeCurrency),
                    automaticPriceDate: purchase.automaticPriceDate
                )
            }
    }

    private static func makeGame(_ game: Components.Schemas.ImportCard.GamePayload) -> ClientCardGame {
        switch game {
        case .onePiece: .onePiece
        case .pokemon: .pokemon
        }
    }

    private static func makeCondition(
        _ condition: Components.Schemas.ImportedCardPurchase.ConditionPayload
    ) -> CardCondition {
        switch condition {
        case .mint: .mint
        case .nearMint: .nearMint
        case .excellent: .excellent
        case .good: .good
        case .played: .played
        case .damaged: .damaged
        }
    }
}
