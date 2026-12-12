import SwiftUI
import TCGClient

public struct TCGDownloadedCollectionScreen: View {
    @State private var cards: TCGCards
    @State private var collections: TCGCollections

    public init(cards: [CardWithPrice], collections: [CardBinderCollection]) {
        self.init(saved: SavedCollection(cards: cards, layouts: collections))
    }

    public init(saved: SavedCollection) {
        let state = DownloadedCollectionState(saved: saved)
        _cards = State(initialValue: state.cards)
        _collections = State(initialValue: state.collections)
    }

    public var body: some View {
        TCGCollectionsScreen()
            .environment(\.tcgCollections, collections)
            .tcgCards(cards)
    }
}
