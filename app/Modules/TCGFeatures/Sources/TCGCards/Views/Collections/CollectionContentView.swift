import SwiftUI
import TCGClient
import TCGDesignSystem

struct CollectionContentView: View {
    @Environment(TCGCards.self) private var cards
    let collections: TCGCollections
    let actions: CollectionNavigationActions
    @Binding var isEditing: Bool
    let systemCollections: [SystemCollectionID]

    var body: some View {
        collectionContent
            #if os(iOS)
                .background {
                    if let selected = collections.selected, collections.view(for: selected.id) == .list {
                        Color(uiColor: .systemBackground)
                    }
                }
            #endif
            .toolbar {
                #if os(iOS)
                    ToolbarItem(placement: .topBarLeading) {
                        CollectionSwitcher(
                            collections: collections,
                            actions: actions,
                            systemCollections: systemCollections
                        )
                    }
                #endif
                ToolbarItemGroup(placement: .primaryAction) {
                    if !cards.isReadOnly {
                        if collections.selected == nil && collections.selectedID == nil {
                            #if os(macOS)
                                CollectionOptionsMenu(collections: collections, actions: actions)
                            #endif
                        } else if collections.selected != nil {
                            if isEditing {
                                CollectionOptionsMenu(collections: collections, actions: actions)
                            }
                            TCGNavigationButton {
                                isEditing.toggle()
                            } label: {
                                if isEditing {
                                    Text("Done", bundle: .module)
                                } else {
                                    Text("Edit collection", bundle: .module)
                                }
                            }
                            .help(isEditing ? Text("Done", bundle: .module) : Text("Edit collection", bundle: .module))
                            .disabled(collections.isWorking)
                        }
                    }
                }
            }
    }

    private var collectionContent: some View {
        Group {
            if let selected = collections.selected, selected.isDisplay {
                CollectionDisplayScreen(collection: selected, collections: collections, editLayout: actions.editLayout)
                    .id(selected.id)
            } else if let selected = collections.selected {
                TCGCardsListScreen(
                    model: TCGCardsListScreenModel(preferences: cards.isReadOnly ? nil : .standard),
                    hidesScrollBackground: true,
                    binder: collections.view(for: selected.id) == .binder ? selected : nil,
                    extraControls: CollectionListControls(
                        collection: selected,
                        collections: collections,
                        isEditing: isEditing,
                        editLayout: actions.editLayout
                    )
                )
                .id(selected.id)
            } else if cards.isReadOnly, let summary = collections.selectedSummary {
                if collections.hasSavedCards(in: summary) {
                    TCGCardsListScreen(
                        model: TCGCardsListScreenModel(preferences: nil),
                        hidesScrollBackground: false
                    )
                    .id(summary.id)
                    .navigationTitle(summary.name)
                } else {
                    ContentUnavailableView {
                        Text(summary.name)
                    } description: {
                        Text("This collection’s cards haven’t been saved on this device.", bundle: .module)
                    }
                }
            } else if collections.selectedID != nil {
                TCGCollectionLoadingView()
            } else {
                TCGCardsListScreen(
                    model: TCGCardsListScreenModel(preferences: cards.isReadOnly ? nil : .standard),
                    hidesScrollBackground: false
                )
            }
        }
    }
}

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
