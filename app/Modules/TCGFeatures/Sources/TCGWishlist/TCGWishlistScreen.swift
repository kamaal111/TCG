import KamaalExtensions
import KamaalUI
import SwiftUI
import TCGCardDetails
import TCGClient
import TCGDesignSystem
import TCGFeatureUI
import TCGModels
import TCGPreferences
import TCGSearchHelp
import TCGWishlistCore

public struct TCGWishlistScreen<AddForm: View>: View {
    @Environment(\.tcgWishlist) private var wishlist
    @Environment(\.tcgPreferences) private var preferences
    @Environment(\.tcgPricePrivacy) private var pricePrivacy
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: TCGWishlistScreenModel

    private let isVisible: Bool
    private let addForm: (PricedCard, @escaping () -> Void) -> AddForm

    public init(isVisible: Bool, @ViewBuilder addForm: @escaping (PricedCard, @escaping () -> Void) -> AddForm) {
        self.init(isVisible: isVisible, model: TCGWishlistScreenModel(preferences: .standard), addForm: addForm)
    }

    init(
        isVisible: Bool,
        model: TCGWishlistScreenModel,
        @ViewBuilder addForm: @escaping (PricedCard, @escaping () -> Void) -> AddForm
    ) {
        self.isVisible = isVisible
        _model = State(initialValue: model)
        self.addForm = addForm
    }

    public var body: some View {
        wishlistList
            .task(id: loadIdentity) {
                guard let loadIdentity else { return }
                await model.search(using: wishlist, currency: loadIdentity.display?.currency)
            }
            .sheet(item: $model.selected) { card in
                TCGSearchDetailView(
                    card: model.entries.first { $0.printingKey == card.printingKey } ?? card,
                    variants: [],
                    isWishlistEntry: true,
                    onWishlistRemoval: { model.didRemove(card) },
                    addForm: addForm
                )
            }
            .wishlistFeedback($model.feedback)
    }

    private var wishlistList: some View {
        @Bindable var filterState = model.filterState
        return TCGCollectionList(
            title: Text("Wishlist", bundle: .module),
            search: .init(
                query: $filterState.query,
                help: TCGCollectionSearchHelp {
                    TCGSearchHelpView(.wishlist(game: filterState.game?.clientGame))
                },
                overlayAboveField: EmptyView()
            ),
            usesGridLayout: false,
            hidesScrollBackground: false,
            onRefresh: refresh,
            data: model.listData(using: wishlist, isVisible: { isVisible && scenePhase == .active })
        ) {
            TCGCollectionFilters(
                state: filterState,
                availableSets: model.availableSetNames,
                availableIllustrators: model.availableIllustrators,
                availableRarities: model.availableRarities,
                tagName: nil,
                tagControl: nil,
                includesUpdateSort: false,
                includesLanguages: true
            )
        } content: { items in
            TCGCollectionRows(
                items: items,
                loadingTitle: model.showsInitialLoading ? Text("Loading wishlist…", bundle: .module) : nil,
                emptyContent: model.showsEmptyWishlist ? emptyWishlist : nil,
                row: wishlistRow
            )
        }
    }

    private func refresh() async {
        await model.refresh(using: wishlist, currency: preferences?.preferredCurrency)
    }

    private struct LoadIdentity: Equatable {
        let filters: CardListFilters
        let display: TCGPreferences.DisplayIdentity?
        let revision: UUID?
    }

    private var loadIdentity: LoadIdentity? {
        guard isVisible, scenePhase == .active else { return nil }
        return LoadIdentity(
            filters: model.filterState.filters,
            display: preferences?.displayIdentity,
            revision: wishlist?.revision
        )
    }

    @ViewBuilder
    private var emptyWishlist: some View {
        if model.filterState.filters.isActive {
            TCGCollectionNoMatches()
        } else {
            ContentUnavailableView {
                Label {
                    Text("Your wishlist is empty", bundle: .module)
                } icon: {
                    Image(systemName: "heart")
                }
            } description: {
                Text("Tap the heart in a search result’s details to save the card.", bundle: .module)
            }
        }
    }

    private func wishlistRow(_ card: PricedCard) -> some View {
        Button {
            model.selected = card
        } label: {
            TCGCollectionRowContent {
                CardImageView(url: card.imageURL)
            } details: {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.name).font(.headline)
                        Text(
                            [card.setName, card.cardNumber, card.variantName].unpacked().joined(separator: " · ")
                        )
                        .foregroundStyle(.secondary)
                    }
                    .ktakeWidthEagerly(alignment: .leading)
                    if pricePrivacy?.hidePrices != true {
                        if let preferences, let display = card.display,
                            display.preferredCurrency != preferences.preferredCurrency
                        {
                            if model.isLoading { ProgressView() }
                        } else {
                            CardHeadlinePrice(card: card)
                        }
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
