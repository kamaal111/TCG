import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGWishlist

struct CollectionSlotEditor: View {
    private enum PickerKind: String, Identifiable {
        case owned
        case wishlist

        var id: Self { self }

        var title: Text {
            switch self {
            case .owned: Text("Choose owned card", bundle: .module)
            case .wishlist: Text("Add from Wishlist", bundle: .module)
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.tcgWishlist) private var wishlist
    @Environment(TCGCards.self) private var cards
    let collection: CardBinderCollection
    let selection: BinderSlotSelection
    let collections: TCGCollections
    @State private var label = ""
    @State private var picker: PickerKind?
    @State private var failure: String?
    @State private var isSaving = false
    @State private var pickerSaved = false

    var body: some View {
        NavigationStack {
            Form {
                TextField(text: $label) { Text("Slot label", bundle: .module) }
                Button {
                    Task { await save(.keep) }
                } label: {
                    Text("Save label", bundle: .module)
                }
                .disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).count > 100)
                Button {
                    picker = .owned
                } label: {
                    PickerKind.owned.title
                }
                if wishlist != nil {
                    Button {
                        picker = .wishlist
                    } label: {
                        PickerKind.wishlist.title
                    }
                }
                if selection.slot?.cardID != nil || selection.slot?.wishlistPrintingKey != nil {
                    Button(role: .destructive) {
                        Task { await save(.empty) }
                    } label: {
                        Text("Clear card from slot", bundle: .module)
                    }
                }
                if let failure { TCGInlineError(failure) }
            }
            .formStyle(.grouped)
            .disabled(isSaving)
            .navigationTitle(Text("Edit slot contents", bundle: .module))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
            }
        }
        .frame(minWidth: 310, minHeight: 240)
        .onAppear { label = selection.slot?.label ?? "" }
        .onChange(of: collections.selected?.revision) {
            guard picker == .owned, !collection.isDisplay, collections.selectedID == collection.id else { return }
            pickerSaved = true
            picker = nil
        }
        .sheet(item: $picker, onDismiss: finishPicker) { kind in
            if kind == .owned && !collection.isDisplay {
                FullCollectionLayoutView(collection: collection, collections: collections) { full in
                    BinderSlotEditor(
                        content: .init(collection: full, position: selection.position, card: selection.card),
                        collections: collections
                    )
                }
            } else {
                CollectionSlotCardPicker(title: kind.title, source: kind == .owned ? .owned : .wishlist) { choice in
                    await save(choice)
                }
            }
        }
    }

    private func finishPicker() {
        if pickerSaved { dismiss() }
    }

    private func save(_ choice: CollectionSlotChoice) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let current = selection.slot
        let cardID: UUID?
        let wishlistKey: String?
        let quantity: Int
        switch choice {
        case .owned(let id):
            cardID = id
            wishlistKey = nil
            quantity = 0
        case .wishlist(let key):
            cardID = nil
            wishlistKey = key
            quantity = 0
        case .empty:
            cardID = nil
            wishlistKey = nil
            quantity = 0
        case .keep:
            cardID = current?.cardID
            wishlistKey = current?.wishlistPrintingKey
            quantity = current?.quantity ?? 0
        }
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let position = selection.position
        let slot = BinderSlot(
            row: position.row,
            column: position.column,
            cardID: cardID,
            quantity: quantity,
            id: current?.id,
            label: text.isEmpty ? nil : text,
            wishlistPrintingKey: wishlistKey
        )
        if await collections.saveSlot(slot, at: position, in: collection, using: cards) {
            if picker == nil {
                dismiss()
            } else {
                pickerSaved = true
                picker = nil
            }
        } else {
            picker = nil
            failure = collections.error?.localizedDescription
        }
    }
}

private enum CollectionSlotChoice: Hashable {
    case owned(UUID)
    case wishlist(String)
    case empty
    case keep
}

private struct CollectionSlotCardPicker: View {
    enum Source { case owned, wishlist }

    struct Item: Identifiable {
        let choice: CollectionSlotChoice
        let name: String
        let image: URL?
        var id: CollectionSlotChoice { choice }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.tcgWishlist) private var wishlist
    @Environment(TCGCards.self) private var cards
    let title: Text
    let source: Source
    let select: (CollectionSlotChoice) async -> Void
    @State private var query = ""
    @State private var items: [Item] = []
    @State private var cursor: String?
    @State private var failure: String?
    @State private var loading = false
    @State private var isSelecting = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    Button {
                        isSelecting = true
                        Task {
                            await select(item.choice)
                            dismiss()
                        }
                    } label: {
                        HStack {
                            CardArtworkView(thumbnailURL: item.image)
                                .frame(width: 32, height: 45)
                            Text(verbatim: item.name)
                        }
                    }
                    .buttonStyle(.plain)
                }
                if loading { ProgressView() }
                if let failure { TCGInlineError(failure) }
                if cursor != nil && !loading {
                    Button {
                        Task { await load(reset: false) }
                    } label: {
                        Text("Load more", bundle: .module)
                    }
                }
                if items.isEmpty && !loading && failure == nil {
                    Text("No matching cards", bundle: .module)
                }
            }
            .disabled(isSelecting)
            .navigationTitle(title)
            .searchable(text: $query)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
            }
            .task(id: query) {
                if !query.isEmpty {
                    do { try await Task.sleep(for: ModuleConfig.searchDebounce) } catch { return }
                }
                await load(reset: true)
            }
        }
        .frame(minWidth: 320, minHeight: 360)
    }

    private func load(reset: Bool) async {
        let input = query
        if reset {
            items = []
            cursor = nil
        }
        failure = nil
        loading = true
        defer { if query == input { loading = false } }
        let filters = CardListFilters(
            game: nil,
            setNames: [],
            illustrators: [],
            query: input,
            rarity: nil,
            sort: nil,
            tagID: nil
        )
        let result: ([Item], String?)
        switch source {
        case .owned:
            switch await cards.cardPage(
                .init(filters: filters, cursor: cursor, collectionID: nil, includesFilterOptions: false)
            ) {
            case .success(let page):
                result = (
                    page.cards.map { Item(choice: .owned($0.card.id), name: $0.card.name, image: $0.imageURL) },
                    page.nextCursor
                )
            case .failure(let error):
                if query == input { failure = error.localizedDescription }
                return
            }
        case .wishlist:
            guard let wishlist else { return }
            switch await wishlist.page(.init(filters: filters, cursor: cursor)) {
            case .success(let page):
                result = (
                    page.entries.compactMap { card in
                        card.printingKey.map { Item(choice: .wishlist($0), name: card.name, image: card.imageURL) }
                    }, page.nextCursor
                )
            case .failure(let error):
                if query == input { failure = error.localizedDescription }
                return
            }
        }
        guard !Task.isCancelled, query == input else { return }
        let existing = Set(items.map(\.id))
        items += result.0.filter { !existing.contains($0.id) }
        cursor = result.1
    }
}
