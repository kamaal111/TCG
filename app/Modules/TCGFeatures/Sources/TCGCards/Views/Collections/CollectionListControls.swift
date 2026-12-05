import SwiftUI
import TCGClient

struct CollectionListControls: View {
    let collection: CardBinderCollection
    let collections: TCGCollections
    let isEditing: Bool
    let editLayout: () -> Void

    var body: some View {
        CollectionViewPicker(collection: collection, collections: collections)
            .padding(.horizontal)
            .padding(.top)
        if isEditing {
            CollectionEditingControls(editLayout: editLayout)
                .padding(.horizontal)
                .padding(.top)
        }
    }
}
