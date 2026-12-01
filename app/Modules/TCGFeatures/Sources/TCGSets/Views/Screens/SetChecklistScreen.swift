import SwiftUI
import TCGClient
import TCGDesignSystem

struct SetChecklistScreen<AddForm: View>: View {
    @State private var model: SetChecklistScreenModel

    let isVisible: Bool
    let collectionRevision: Int
    private let onWishlistMembershipChange: (String, Bool) -> Void
    private let addForm: (PricedCard, @escaping () -> Void) -> AddForm

    init(
        model: SetChecklistScreenModel,
        isVisible: Bool,
        collectionRevision: Int,
        onWishlistMembershipChange: @escaping (String, Bool) -> Void,
        @ViewBuilder addForm: @escaping (PricedCard, @escaping () -> Void) -> AddForm
    ) {
        _model = State(initialValue: model)
        self.isVisible = isVisible
        self.collectionRevision = collectionRevision
        self.onWishlistMembershipChange = onWishlistMembershipChange
        self.addForm = addForm
    }

    var body: some View {
        TCGCollectionList(
            title: Text(model.destination.set.name),
            search: TCGCollectionSearch<Text>(
                query: $model.query,
                prompt: Text("Card name or number", bundle: .module),
                focus: nil,
                help: TCGCollectionSearchHelp(text: searchHelpText),
                onSubmit: nil
            ),
            hidesScrollBackground: false,
            onRefresh: refresh,
            data: model.listData(request: { request }, isVisible: { isVisible })
        ) {
            SetChecklistHeader(
                summary: model.summary,
                filter: $model.filter,
                order: $model.order,
                availableRarities: model.availableRarities,
                rarity: $model.rarity
            )
        } content: { items in
            SetChecklistGrid(cards: items) { model.selected = $0 }
                .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 8, trailing: 8))
                .listRowSeparator(.hidden)
            if model.showsEmpty {
                if model.page.hasLoaded {
                    emptyMessage.foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
        }
        #if os(iOS)
            .toolbarTitleDisplayMode(.inline)
        #endif
        .task(id: isVisible ? request : nil) { [request = request] in
            guard isVisible else { return }
            await model.search(request)
        }
        .sheet(item: $model.selected) { card in
            SetChecklistCardDetail(
                destination: model.destination,
                card: card,
                onWishlistMembershipChange: onWishlistMembershipChange,
                addForm: addForm
            )
        }
    }

    private var searchHelpText: Text {
        Text(
            """
            Enter part of a card name, such as Pikachu or Nami, or a collector number, \
            such as 025/165 or OP01-016. Search covers the current set and uses your active filters.
            """,
            bundle: .module
        )
    }

    private var emptyMessage: Text {
        if request.query != nil {
            Text("No matching cards", bundle: .module)
        } else {
            Text("No cards in this view", bundle: .module)
        }
    }

    private func refresh() async {
        await model.refresh(request)
    }

    private var request: SetChecklistScreenModel.Request {
        model.request(collectionRevision: collectionRevision)
    }
}
