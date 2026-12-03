import SwiftUI
import TCGClient

public struct TCGDownloadedCollectionScreen: View {
    @State private var cards: TCGCards
    @State private var collections: TCGCollections

    public init(cards: [CardWithPrice], collections: [CardBinderCollection]) {
        self.init(saved: SavedCollection(cards: cards, layouts: collections))
    }

    public init(saved: SavedCollection) {
        let client = TCGClient.default()
        let cardState = TCGCards(client: client)
        let collectionState = TCGCollections(client: client, defaults: nil)
        cardState.useDownloadedCards(saved.cards)
        collectionState.useDownload(saved)
        _cards = State(initialValue: cardState)
        _collections = State(initialValue: collectionState)
    }

    public var body: some View {
        TCGCollectionsScreen()
            .environment(\.tcgCollections, collections)
            .tcgCards(cards)
    }
}
