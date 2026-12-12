import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGFeatureUI
import TCGSearchHelp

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

    private var filters: some View {
        TCGSortFilterControls(
            summary: [
                TCGSortFilterControls.orderSummary(model.resultOrder),
                TCGSortFilterControls.ownershipLabel(model.filter),
            ],
            controls: [
                .resultOrder(
                    selection: $model.resultOrder,
                    choices: [.collectorNumberAscending, .collectorNumberDescending] + CardListSort.collectionOptions
                ),
                .ownership(selection: $model.filter),
                .rarity(available: model.availableRarities, selection: $model.rarity),
            ],
            options: [
                .illustrators(
                    game: model.destination.game,
                    available: model.availableIllustrators,
                    selection: $model.illustrators.labels
                )
            ]
        )
    }

    var body: some View {
        TCGCollectionList(
            title: Text(model.destination.set.name),
            search: TCGCollectionSearch(
                query: $model.query,
                prompt: searchPrompt,
                focus: nil,
                help: TCGCollectionSearchHelp {
                    TCGSearchHelpView(.checklist(game: model.destination.game))
                },
                onSubmit: nil,
                overlayAboveField: EmptyView()
            ),
            usesGridLayout: true,
            hidesScrollBackground: false,
            onRefresh: refresh,
            data: model.listData(request: { request }, isVisible: { isVisible })
        ) {
            filters
        } content: { items in
            SetChecklistHeader(summary: model.summary)
            SetChecklistGrid(cards: items) { model.selected = $0 }
                #if os(iOS)
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                #endif
            if model.page.showsInitialLoading {
                TCGListLoadingRow(title: Text("Loading checklist…", bundle: .module))
            } else if model.showsEmpty {
                emptyMessage.foregroundStyle(.secondary)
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

    private var searchPrompt: Text {
        switch model.destination.game {
        case .pokemon: Text("Name, number, or illustrator", bundle: .module)
        case .onePiece: Text("Card name or number", bundle: .module)
        }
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
