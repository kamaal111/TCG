import SwiftUI
import TCGClient
import TCGDesignSystem

struct CollectionDisplayScreen: View {
    @Environment(TCGCards.self) private var cards
    @Environment(\.isEditingCollection) private var isEditing
    let collection: CardBinderCollection
    let collections: TCGCollections
    let editLayout: () -> Void
    @State private var page: BinderPageCards?
    @State private var failure: String?
    @State private var selection: BinderSlotSelection?

    var body: some View {
        VStack {
            if isEditing && !cards.isReadOnly {
                Button(action: editLayout) { Text("Edit layout", bundle: .module) }
            }
            if let failure {
                TCGInlineError(failure)
                Button {
                    Task { await load(force: true) }
                } label: {
                    Text("Retry", bundle: .module)
                }
            }
            if let pageID = collection.pages.first?.id, let page, let slots = page.slots {
                CollectionDisplayGrid(
                    collection: collection,
                    pageID: pageID,
                    slots: slots,
                    ownedCards: page.cards,
                    wishlistCards: page.wishlist
                ) {
                    selection = $0
                }
            } else if failure == nil {
                TCGCollectionLoadingView()
            }
        }
        .padding()
        .navigationTitle(collection.name)
        .task(id: collection.revision) { await load(force: false) }
        .sheet(item: $selection) { selection in
            if !cards.isReadOnly && (isEditing || selection.card == nil) {
                CollectionSlotEditor(collection: collection, selection: selection, collections: collections)
            } else if let card = selection.card {
                TCGCardDetailScreen(model: .init(card: card))
            }
        }
    }

    private func load(force: Bool) async {
        guard let id = collection.pages.first?.id else { return }
        let result = await collections.page(id, using: cards, force: force)
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let result):
            page = result
            failure = nil
        case .failure(let error):
            failure = error.localizedDescription
        }
    }
}
