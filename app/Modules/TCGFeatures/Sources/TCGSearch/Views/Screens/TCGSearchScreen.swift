//
//  TCGSearchScreen.swift
//  TCGFeatures
//

import KamaalExtensions
import SwiftUI
import TCGCardDetails
import TCGClient
import TCGDesignSystem
import TCGListSupport
import TCGModels
import TCGWishlist

public struct TCGSearchScreen<AddForm: View>: View {
    @Environment(TCGSearch.self) private var search
    @Environment(\.tcgWishlist) private var wishlist

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var isSearchFocused: Bool
    @State private var isShowingHistory = false
    @State private var isConfirmingClear = false
    @State private var model: TCGSearchScreenModel
    @State private var groupToAdd: CardVariantGroup?

    private let addForm: (PricedCard, @escaping () -> Void) -> AddForm

    public init(@ViewBuilder addForm: @escaping (PricedCard, @escaping () -> Void) -> AddForm) {
        self.init(gameSelection: TCGGameSelection(preferences: .standard), addForm: addForm)
    }

    public init(
        gameSelection: TCGGameSelection,
        @ViewBuilder addForm: @escaping (PricedCard, @escaping () -> Void) -> AddForm
    ) {
        _model = State(
            initialValue: TCGSearchScreenModel(
                preferences: .standard,
                debounce: CardQueryConfiguration.queryDebounce,
                gameSelection: gameSelection
            )
        )
        self.addForm = addForm
    }

    init(
        model: TCGSearchScreenModel,
        @ViewBuilder addForm: @escaping (PricedCard, @escaping () -> Void) -> AddForm
    ) {
        _model = State(initialValue: model)
        self.addForm = addForm
    }

    public var body: some View {
        collectionList
            .tcgRootSettingsButton()
            .onAppear {
                model.updateGame(model.gameSelection.game, using: search)
                model.resumeSearchIfNeeded(using: search)
            }
            .onChange(of: model.gameSelection.game) { _, game in
                model.updateGame(game, using: search)
            }
            .onDisappear(perform: finishEditing)
            .onChange(of: isSearchFocused) { _, focused in model.isSearchFocused = focused }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { finishEditing() }
                if phase == .active { model.resumeSearchIfNeeded(using: search) }
            }
            .navigationDestination(isPresented: $isShowingHistory) {
                TCGSearchHistoryScreen(
                    history: search.history,
                    game: model.game,
                    onSelect: { entry in
                        isShowingHistory = false
                        selectHistory(entry)
                    },
                    onRemove: { model.removeHistory($0, using: search) },
                    onClear: { model.clearHistory(using: search) }
                )
            }
            .confirmationDialog(
                Text("Clear search history?", bundle: .module),
                isPresented: $isConfirmingClear,
                titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    model.clearHistory(using: search)
                } label: {
                    Text("Clear history", bundle: .module)
                }
                Button(role: .cancel) {
                } label: {
                    Text("Cancel", bundle: .module)
                }
            } message: {
                Text("This removes searches for the selected game from this device.", bundle: .module)
            }
            .toast(model.toast, type: .error, dismiss: model.dismissToast)
            .onChange(of: search.displayRefreshError) { _, error in
                if let error { model.show(error) }
            }
            .sheet(item: $model.presentedDetail) { group in
                CardVariantDestination(group: group, purpose: .details) { card in
                    TCGSearchDetailView(
                        card: card,
                        variants: group.variants,
                        isWishlistEntry: false,
                        onWishlistRemoval: { model.wishlistFeedback = WishlistFeedback(saved: false) },
                        addForm: addForm
                    )
                }
            }
            .sheet(item: $groupToAdd, onDismiss: model.checkAcquiredPrinting) { group in
                CardVariantDestination(group: group, purpose: .add) { card in
                    addForm(card) { recordAcquiredPrinting(card) }
                }
            }
            .modifier(
                WishlistAcquisitionPrompt(printingKey: $model.acquiredPrintingKey) { removedKey in
                    if let removedKey {
                        search.setWishlistMembership(false, for: removedKey)
                        model.wishlistFeedback = WishlistFeedback(saved: false)
                    }
                }
            )
            .wishlistFeedback($model.wishlistFeedback)
            .modifier(CardArtworkPresentation(group: $model.presentedImage))
            .cardArtworkCachePolicy(.search)
    }

    private func recordAcquiredPrinting(_ card: PricedCard) {
        let selected = TCGSearchDetailView<AddForm>.latestCard(for: card, in: search.results)
        guard wishlist != nil, selected.isWishlisted == true else { return }
        model.pendingAddedPrintingKey = selected.printingKey
    }

    private var collectionList: some View {
        TCGCollectionList(
            title: Text("Card search", bundle: .module),
            search: .init(
                query: queryBinding,
                prompt: searchPrompt,
                focus: $isSearchFocused,
                help: TCGCollectionSearchHelp { TCGSearchHelpView(game: model.game) },
                onSubmit: { await model.performSearch(using: search) }
            ),
            hidesScrollBackground: false,
            onRefresh: nil,
            data: model.listData(using: search, isVisible: { scenePhase == .active })
        ) {
            TCGSearchFilters(
                game: model.game,
                mode: modeBinding,
                languages: languagesBinding,
                gameSelection: gameBinding,
                availableSetNames: model.availableSetNames(using: search),
                setNames: $model.setNames,
                availableRarities: availableRarities,
                rarity: rarityBinding
            )
        } content: { items in
            historySuggestions
            searchResults(items)
        }
    }

    private var searchPrompt: Text {
        Text(
            model.mode == .illustrator
                ? LocalizedStringKey("Illustrator name")
                : model.game == .pokemon
                    ? LocalizedStringKey("Card, number, or illustrator")
                    : LocalizedStringKey("Card name or number"),
            bundle: .module
        )
    }

    private var availableRarities: Set<String> {
        guard model.mode == .card else { return [] }
        return search.availableRarities(game: model.game, languages: model.languages)
    }

    private var rarityBinding: Binding<CardFilterSelection> {
        Binding(get: { model.rarity }, set: { model.updateRarity($0, using: search) })
    }

    private var modeBinding: Binding<ClientCardSearchMode> {
        Binding(get: { model.mode }, set: { model.updateMode($0, using: search) })
    }

    private var gameBinding: Binding<CardGame> {
        Binding(
            get: { CardGame(client: model.game) },
            set: { newValue in model.updateGame(newValue.clientGame, using: search) }
        )
    }

    private var languagesBinding: Binding<Set<ClientCardLanguage>> {
        Binding(get: { model.languages }, set: { model.updateLanguages($0, using: search) })
    }

    private var queryBinding: Binding<String> {
        Binding(get: { model.query }, set: { model.updateQuery($0, using: search) })
    }

    private func selectHistory(_ entry: TCGSearchHistoryEntry) {
        isSearchFocused = false
        Task { await model.selectHistory(entry, using: search) }
    }

    private func finishEditing() {
        isSearchFocused = false
        model.finishEditing(using: search)
    }

    @ViewBuilder
    private var recentSearches: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                recentSearchesTitle
                clearHistoryButton
            }
        } else {
            HStack {
                recentSearchesTitle
                Spacer()
                clearHistoryButton
            }
        }
        TCGSearchHistoryRows(
            entries: Array(search.history.entries(for: model.game).prefix(5)),
            onSelect: selectHistory,
            onRemove: { model.removeHistory($0, using: search) }
        )
        if search.history.entries(for: model.game).count > 5 {
            Button {
                finishEditing()
                isShowingHistory = true
            } label: {
                Text("See all", bundle: .module)
            }
            .buttonStyle(.borderless)
        }
    }

    private var recentSearchesTitle: some View {
        Text("Recent searches", bundle: .module)
            .font(.headline)
    }

    private var clearHistoryButton: some View {
        Button {
            isConfirmingClear = true
        } label: {
            Text("Clear history", bundle: .module)
        }
        .buttonStyle(.borderless)
    }

    @ViewBuilder
    private var historySuggestions: some View {
        let suggestions = search.history.suggestions(for: model.query, game: model.game, mode: model.mode)
        if model.isSearchFocused && !suggestions.isEmpty {
            Text("Recent searches", bundle: .module)
                .font(.headline)
            TCGSearchHistoryRows(
                entries: suggestions,
                onSelect: selectHistory,
                onRemove: { model.removeHistory($0, using: search) }
            )
        }
    }

    @ViewBuilder
    private func searchResults(_ items: [CardVariantGroup]) -> some View {
        if search.isSearching {
            HStack {
                Spacer()
                ProgressView { Text("Searching…", bundle: .module) }
                Spacer()
            }
            #if !os(macOS)
                .listRowSeparator(.hidden)
            #endif
        }
        if !model.hasQuery {
            if search.history.entries(for: model.game).isEmpty {
                TCGCollectionEmptyContent { emptySearch }
            } else {
                recentSearches
            }
        } else {
            if model.showsNoResults(using: search) {
                TCGCollectionEmptyContent { noResults }
            } else if search.hasSearched && !search.results.isEmpty && items.isEmpty {
                TCGCollectionEmptyContent {
                    TCGCollectionNoMatches(details: Text("Change your set filter to see more cards.", bundle: .module))
                }
            } else {
                TCGCollectionRows(items: items, row: searchRow)
            }
        }
    }

    private func searchRow(_ group: CardVariantGroup) -> some View {
        PricedCardRow(
            group: group,
            actions: .init(
                add: {
                    finishEditing()
                    groupToAdd = group
                },
                showDetails: {
                    finishEditing()
                    model.showDetails(of: group)
                },
                exploreImage: {
                    finishEditing()
                    model.exploreImage(of: group)
                }
            )
        )
    }

    private var emptySearch: some View {
        ContentUnavailableView(
            label: {
                Label {
                    Text("Search cards", bundle: .module)
                } icon: {
                    Image(systemName: "magnifyingglass")
                }
            },
            description: {
                Text(
                    model.mode == .illustrator
                        ? LocalizedStringKey("Try an illustrator name, like Mitsuhiro Arita.")
                        : model.game == .pokemon
                            ? LocalizedStringKey(
                                "Enter a card name, number, or illustrator to see current market pricing."
                            )
                            : LocalizedStringKey(
                                "Enter a card name or full card number to see current market pricing."
                            ),
                    bundle: .module
                )
            }
        )
    }

    private var noResults: some View {
        ContentUnavailableView(
            label: {
                Label {
                    Text("No match", bundle: .module)
                } icon: {
                    Image(systemName: "rectangle.and.text.magnifyingglass")
                }
            },
            description: {
                Text(
                    model.mode == .illustrator
                        ? LocalizedStringKey("Try an illustrator name, like Mitsuhiro Arita.")
                        : model.game == .pokemon
                            ? LocalizedStringKey(
                                "Try a card name, a set and printed number, or an illustrator like Akira Egawa."
                            )
                            : LocalizedStringKey(
                                "Try a card number, like OP14-069, or a name and card number, like Nami OP01-016."
                            ),
                    bundle: .module
                )
            }
        )
    }
}
