import KamaalExtensions
import SwiftUI
import TCGCardDetails
import TCGClient
import TCGCollectionsCore
import TCGWishlistCore

public struct TCGCollectionsScreen<Wishlist: View>: View {
    @Environment(\.tcgCollections) private var collections
    @Environment(TCGCards.self) private var cards
    private let wishlist: Wishlist?
    @State private var name = ""
    @State private var isRenaming = false
    @State private var isCreating = false
    @Environment(\.tcgWishlist) private var wishlistState
    @State private var isDeleting = false
    @State private var isEditingLayout = false
    @State private var isEditingCollection = false

    public init() where Wishlist == EmptyView { wishlist = nil }

    public init(@ViewBuilder wishlist: () -> Wishlist) {
        self.wishlist = wishlist()
    }

    public var body: some View {
        Group {
            if let collections {
                #if os(macOS)
                    NavigationSplitView {
                        CollectionSidebar(
                            collections: collections,
                            systemCollections: systemCollections
                        )
                    } detail: {
                        destination(collections)
                    }
                #else
                    NavigationStack {
                        destination(collections).tcgRootSettingsButton()
                    }
                #endif
            } else {
                TCGCollectionLoadingView()
            }
        }
        .environment(\.isEditingCollection, isEditingCollection)
        .onChange(of: collections?.destination.available(in: systemCollections)) {
            isEditingCollection = false
            isEditingLayout = false
            isRenaming = false
            isCreating = false
            isDeleting = false
        }
        .safeAreaInset(edge: .bottom) {
            if cards.allocationAdjustments > 0 {
                CollectionAllocationNotice(
                    count: cards.allocationAdjustments,
                    dismiss: { cards.allocationAdjustments = 0 }
                )
            }
        }
        .onChange(of: wishlistState?.revision) {
            if let collections { Task { await collections.refresh(using: cards, force: false) } }
        }
        .sheet(isPresented: $isCreating) {
            if let collections {
                NewCollectionScreen(allowsDisplays: true) { payload in
                    if await collections.createAndSelect(payload, using: cards) { return .success(()) }
                    return .failure(collections.error ?? .unavailable)
                }
            }
        }
        .alert(Text("Rename collection", bundle: .module), isPresented: $isRenaming) {
            TextField(text: $name) { Text("Name", bundle: .module) }
            Button {
                Task { await saveName() }
            } label: {
                Text("Save", bundle: .module)
            }
            .disabled(name.trimmingByWhitespacesAndNewLines.isEmpty)
            Button(role: .cancel) {
            } label: {
                Text("Cancel", bundle: .module)
            }
        }
        .confirmationDialog(
            Text("Delete this collection? Its cards will move to Unfiled.", bundle: .module),
            isPresented: $isDeleting,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                Task {
                    guard isEditingCollection else { return }
                    if let collections, let selected = collections.selected {
                        _ = await collections.delete(selected, using: cards)
                    }
                }
            } label: {
                Text("Delete collection", bundle: .module)
            }
        }
        .sheet(isPresented: $isEditingLayout) {
            if let collections, let selected = collections.selected {
                FullCollectionLayoutView(collection: selected, collections: collections) { full in
                    switch full.kind.layoutStyle {
                    case .binder:
                        BinderLayoutEditor(collection: full, collections: collections)
                    case .display:
                        if let page = full.pages.first {
                            DisplayLayoutEditor(
                                collection: full,
                                collections: collections,
                                draft: DisplayLayoutDraft(collection: full, page: page)
                            )
                        } else {
                            Text("Collection unavailable", bundle: .module)
                        }
                    }
                }
                .environment(cards)
            }
        }
        .alert(
            Text("Collection unavailable", bundle: .module),
            isPresented: Binding(get: { collections?.error != nil }, set: { if !$0 { collections?.error = nil } })
        ) {
            Button {
                Task { await collections?.reload(using: cards, force: true, loadsList: true) }
            } label: {
                Text("Refresh", bundle: .module)
            }
            Button(role: .cancel) {
                collections?.error = nil
            } label: {
                Text("Keep editing", bundle: .module)
            }
        } message: {
            Text(collections?.error?.localizedDescription ?? "")
        }
    }

    private var systemCollections: [SystemCollectionID] {
        wishlist == nil ? [.allCards] : [.allCards, .wishlist]
    }

    @ViewBuilder
    private func destination(_ collections: TCGCollections) -> some View {
        switch collections.destination.available(in: systemCollections) {
        case .system(.wishlist):
            wishlist
                #if os(iOS)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            CollectionSwitcher(
                                collections: collections,
                                actions: navigationActions,
                                systemCollections: systemCollections
                            )
                        }
                    }
                #endif
        case .system(.allCards), .named:
            CollectionContentView(
                collections: collections,
                actions: navigationActions,
                isEditing: $isEditingCollection,
                systemCollections: systemCollections
            )
        }
    }

    private var navigationActions: CollectionNavigationActions {
        .init(
            create: createCollection,
            rename: renameCollection,
            delete: { isDeleting = true },
            editLayout: { isEditingLayout = true }
        )
    }

    private func createCollection() {
        isCreating = true
    }

    private func renameCollection(_ collection: CardBinderCollection) {
        guard isEditingCollection else { return }
        name = collection.name
        isRenaming = true
    }

    private func saveName() async {
        guard isEditingCollection, let collections, var collection = collections.selected else { return }
        collection.name = name.trimmingByWhitespacesAndNewLines
        _ = await collections.update(collection, using: cards)
    }
}
