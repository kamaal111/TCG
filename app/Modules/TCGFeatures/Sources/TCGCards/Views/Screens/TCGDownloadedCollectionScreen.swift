import SwiftUI
import TCGClient

public struct TCGDownloadedCollectionScreen: View {
    @State private var cards: TCGCards
    @State private var collections: TCGCollections

    public init(cards: [CardWithPrice], collections: [CardBinderCollection]) {
        var saved = SavedCollection()
        saved.include(cards: cards, layouts: collections)
        self.init(saved: saved)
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
