import SwiftUI
import TCGClient
import TCGDesignSystem

struct SetChecklistScreen<AddForm: View>: View {
    @Environment(TCGSets.self) private var sets
    @State private var model: SetChecklistScreenModel

    let destination: CatalogSetDestination
    let isVisible: Bool
    let collectionRevision: Int
    private let onWishlistMembershipChange: (String, Bool) -> Void
    private let addForm: (PricedCard, @escaping () -> Void) -> AddForm

    init(
        destination: CatalogSetDestination,
        isVisible: Bool,
        collectionRevision: Int,
        onWishlistMembershipChange: @escaping (String, Bool) -> Void,
        addForm: @escaping (PricedCard, @escaping () -> Void) -> AddForm
    ) {
        self.init(
            destination: destination,
            isVisible: isVisible,
            collectionRevision: collectionRevision,
            model: SetChecklistScreenModel(destination: destination),
            onWishlistMembershipChange: onWishlistMembershipChange,
            addForm: addForm
        )
    }

    init(
        destination: CatalogSetDestination,
        isVisible: Bool,
        collectionRevision: Int,
        model: SetChecklistScreenModel,
        onWishlistMembershipChange: @escaping (String, Bool) -> Void,
        @ViewBuilder addForm: @escaping (PricedCard, @escaping () -> Void) -> AddForm
    ) {
        _model = State(initialValue: model)
        self.destination = destination
        self.isVisible = isVisible
        self.collectionRevision = collectionRevision
        self.onWishlistMembershipChange = onWishlistMembershipChange
        self.addForm = addForm
    }

    var body: some View {
        TCGCollectionList(
            title: Text(destination.set.name),
            hidesScrollBackground: false,
            onRefresh: refresh,
            data: model.listData(using: sets, request: { request }, isVisible: { isVisible })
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
                    Text("No cards in this view", bundle: .module)
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
        }
        .task(id: isVisible ? request : nil) {
            guard isVisible else { return }
            await model.search(request, using: sets)
        }
        .sheet(item: $model.selected) { card in
            SetChecklistCardDetail(
                destination: destination,
                card: card,
                onWishlistMembershipChange: onWishlistMembershipChange,
                addForm: addForm
            )
        }
    }

    private func refresh() async {
        await model.refresh(request, using: sets)
    }

    private var request: SetChecklistScreenModel.Request {
        model.request(collectionRevision: collectionRevision)
    }
}
