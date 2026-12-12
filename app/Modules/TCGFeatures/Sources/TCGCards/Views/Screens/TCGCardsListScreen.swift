//
//  TCGCardsListScreen.swift
//  TCGFeatures
//
//  Created by Kamaal M Farah on 7/20/26.
//

import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGFeatureUI
import TCGModels
import TCGPreferences
import TCGSearchHelp

public struct TCGCardsListScreen: View {
    @Environment(\.tcgPricePrivacy) private var pricePrivacy
    @Environment(\.tcgCollections) private var collections
    @Environment(TCGCards.self) private var cardCollection

    @State private var model: TCGCardsListScreenModel
    @State private var showsTagFilter = false

    private let binder: CardBinderCollection?
    private let extraControls: CollectionListControls?
    private let hidesScrollBackground: Bool

    public init() {
        self.init(model: TCGCardsListScreenModel(preferences: .standard), hidesScrollBackground: false)
    }

    init(model: TCGCardsListScreenModel, hidesScrollBackground: Bool) {
        self.init(model: model, hidesScrollBackground: hidesScrollBackground, binder: nil, extraControls: nil)
    }

    init(
        model: TCGCardsListScreenModel,
        hidesScrollBackground: Bool,
        binder: CardBinderCollection?,
        extraControls: CollectionListControls?
    ) {
        _model = State(initialValue: model)
        self.hidesScrollBackground = hidesScrollBackground
        self.binder = binder
        self.extraControls = extraControls
    }

    public var body: some View {
        content
            .sheet(item: $model.presentedForm) { route in
                switch route {
                case .detail(let card): TCGCardDetailScreen(model: .init(card: card))
                case .edit(let card): TCGCardFormScreen(model: .init(editing: card))
                case .tags(let card): TCGCardTagsScreen(card: card)
                }
            }
            .sheet(isPresented: $showsTagFilter) {
                CardTagPicker(
                    title: Text("Filter by tag", bundle: .module),
                    allowsClearing: true,
                    selectedID: model.selectedTag?.id,
                    initialSearch: "",
                    needsFreshPage: false,
                    onSelect: { model.selectedTag = $0 },
                    onCreate: nil
                )
            }
            .alert(
                Text("Delete card?", bundle: .module),
                isPresented: isConfirmingDeletion,
                presenting: model.cardToDelete
            ) { card in
                Button(role: .destructive) {
                    Task { await model.delete(card, using: cardCollection) }
                } label: {
                    Text("Delete", bundle: .module)
                }
                Button(role: .cancel) {
                } label: {
                    Text("Cancel", bundle: .module)
                }
            } message: { card in
                Text("Delete all saved copies of \(card.name)?", bundle: .module)
            }
            .cardImage(url: $model.presentedImageURL)
            .task(id: binder == nil ? model.filters : nil) {
                guard binder == nil else { return }
                await model.resumeLoadIfNeeded(using: cardCollection)
            }
            .toast(model.toast, type: .error, dismiss: model.dismissToast)
            .onChange(of: cardCollection.displayRefreshError) { _, error in
                if let error { model.show(error) }
            }
    }

    private var isConfirmingDeletion: Binding<Bool> {
        Binding(
            get: { model.cardToDelete != nil },
            set: { if !$0 { model.cardToDelete = nil } }
        )
    }

    private var deleteCards: ((IndexSet) -> Void)? {
        guard !cardCollection.isReadOnly, !model.isMutatingCard else { return nil }
        return { offsets in
            Task { await model.delete(at: offsets, using: cardCollection) }
        }
    }

    private var collectionTitle: String {
        guard let collection = cardCollection.selectedCollectionSummary else {
            return String(localized: "All cards", bundle: .module)
        }
        return collection.isUnfiled ? String(localized: "Unfiled", bundle: .module) : collection.name
    }

    private var content: some View {
        #if os(iOS)
            collectionList
        #else
            collectionList.collectionPriceStatus(isVisible: showsPriceStatus, bottomInset: 8)
        #endif
    }

    private var showsPriceStatus: Bool {
        binder == nil && model.showsPriceProgress(using: cardCollection)
            && cardCollection.displayRefreshError == nil && pricePrivacy?.hidePrices != true
    }

    @ViewBuilder
    private var searchPriceStatus: some View {
        #if os(iOS)
            if showsPriceStatus { CollectionPriceStatus() }
        #else
            EmptyView()
        #endif
    }

    private var collectionList: some View {
        @Bindable var filterState = model.filterState
        return TCGCollectionList(
            title: binder == nil ? Text(verbatim: collectionTitle) : nil,
            search: .init(
                query: $filterState.query,
                help: TCGCollectionSearchHelp {
                    TCGSearchHelpView(
                        .collection(game: filterState.game?.clientGame, downloaded: cardCollection.isReadOnly)
                    )
                },
                overlayAboveField: searchPriceStatus
            ),
            usesGridLayout: false,
            hidesScrollBackground: hidesScrollBackground,
            onRefresh: refresh,
            data: model.listData(using: cardCollection),
            showsAlternate: binder != nil,
            extraControls: extraControls
        ) {
            TCGCollectionFilters(
                state: filterState,
                availableSets: cardCollection.availableSetNames,
                availableIllustrators: cardCollection.availableIllustrators,
                availableRarities: cardCollection.availableRarities,
                tagName: model.selectedTag.map { cardCollection.currentTag($0).name },
                tagControl: binder == nil
                    ? .action(
                        id: "tag",
                        title: Text("Filter by tag", bundle: .module),
                        isFiltering: model.selectedTag != nil
                    ) { showsTagFilter = true }
                    : nil,
                includesUpdateSort: true,
                includesLanguages: binder == nil
            )
        } content: { items in
            listResults(items)
        } alternate: {
            if let binder {
                TCGBinderScreen(collection: binder)
            }
        }
    }

    private func refresh() async {
        if let collections {
            await collections.refresh(using: cardCollection, force: true)
        } else {
            await cardCollection.refresh(force: true)
        }
    }

    private func listResults(_ items: [CardWithPrice]) -> some View {
        TCGCollectionRows(
            items: items,
            id: \.card.id,
            onDelete: deleteCards,
            loadingTitle: cardCollection.isLoading ? TCGCollectionLoadingView.title : nil,
            emptyContent: model.showsEmptyCollection(using: cardCollection) ? emptyCollection : nil,
            row: cardButton
        )
    }

    @ViewBuilder
    private var emptyCollection: some View {
        if model.filters.isActive {
            TCGCollectionNoMatches()
        } else {
            ContentUnavailableView(
                "No cards",
                systemImage: "rectangle.stack.badge.plus",
                description: Text("Find a printing in Search or Wishlist to add your first card.", bundle: .module)
            )
        }
    }

    private func cardButton(for cardWithPrice: CardWithPrice) -> some View {
        VStack(alignment: .leading) {
            CardRow(
                cardWithPrice: cardWithPrice,
                showDetails: { model.showDetails(of: cardWithPrice) },
                exploreImage: { model.exploreImage(of: cardWithPrice) }
            )
            if let collection = cardCollection.selectedCollection {
                let total = cardWithPrice.card.totalQuantity
                let unplaced = max(0, total - collection.allocatedCopies(of: cardWithPrice.card.id))
                Text("\(unplaced) unplaced", bundle: .module).font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button {
                model.showDetails(of: cardWithPrice)
            } label: {
                Label {
                    Text("View", bundle: .module)
                } icon: {
                    Image(systemName: "eye")
                }
            }
            if !cardCollection.isReadOnly {
                Button {
                    model.showEdit(for: cardWithPrice)
                } label: {
                    Label {
                        Text("Edit", bundle: .module)
                    } icon: {
                        Image(systemName: "pencil")
                    }
                }
                .disabled(model.isMutatingCard)
                Button {
                    model.presentedForm = .tags(cardWithPrice.card)
                } label: {
                    Label {
                        Text("Tag", bundle: .module)
                    } icon: {
                        Image(systemName: "tag")
                    }
                }
                .disabled(model.isMutatingCard)
                collectionMenu(for: cardWithPrice.card)
                Button(role: .destructive) {
                    model.cardToDelete = cardWithPrice.card
                } label: {
                    Label {
                        Text("Delete", bundle: .module)
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
                .disabled(model.isMutatingCard)
            }
        }
    }

    private func collectionMenu(for card: Card) -> some View {
        let destinations = model.destinations(for: card, in: collections?.collections ?? [])
        return Menu {
            ForEach(destinations) { destination in
                Button {
                    Task { await model.move(card, to: destination, using: cardCollection) }
                } label: {
                    CollectionTitle(collection: destination)
                }
            }
        } label: {
            if card.collectionID == nil {
                Label {
                    Text("Add to collection", bundle: .module)
                } icon: {
                    Image(systemName: "folder.badge.plus")
                }
            } else {
                Label {
                    Text("Move to another collection", bundle: .module)
                } icon: {
                    Image(systemName: "folder")
                }
            }
        }
        .disabled(destinations.isEmpty || model.isMutatingCard)
    }
}
