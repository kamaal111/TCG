import TCGClient
import TCGUtils

@MainActor
struct DownloadedCollectionState {
    let cards: TCGCards
    let collections: TCGCollections

    init(saved: SavedCollection) {
        let client = TCGClient.default()
        let cardState = TCGCards(
            client: client,
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let collectionState = TCGCollections(
            client: client,
            defaults: nil,
            logger: TCGLogging.logger(from: TCGCollections.self)
        )
        cardState.useDownloadedCards(saved.cards)
        collectionState.useDownload(saved)
        cards = cardState
        collections = collectionState
    }
}
