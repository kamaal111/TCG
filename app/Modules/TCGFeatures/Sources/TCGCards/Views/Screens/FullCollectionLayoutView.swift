import SwiftUI
import TCGClient
import TCGDesignSystem

struct FullCollectionLayoutView<Content: View>: View {
    let collection: CardBinderCollection
    let collections: TCGCollections
    @ViewBuilder let content: (CardBinderCollection) -> Content
    @State private var result: Result<CardBinderCollection, CollectionsError>?

    var body: some View {
        Group {
            switch result {
            case .success(let layout): content(layout)
            case .failure(let error):
                VStack {
                    TCGInlineError(error.localizedDescription)
                    Button {
                        Task { await load() }
                    } label: {
                        Text("Retry", bundle: .module)
                    }
                }
                .padding()
            case nil: TCGCollectionLoadingView().padding()
            }
        }
        .task(id: collection.id) { await load() }
    }

    private func load() async {
        result = await collections.fullLayout(collection)
    }
}
