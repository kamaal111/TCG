import SwiftUI
import TCGClient
import TCGDesignSystem

struct CollectionDisplayScreen: View {
    @Environment(TCGCards.self) private var cards
    @Environment(\.isEditingCollection) private var isEditing
    let collection: CardBinderCollection
    let collections: TCGCollections
    let editLayout: () -> Void
    @State private var page: BinderPageCards?
    @State private var failure: String?
    @State private var selection: BinderSlotSelection?

    var body: some View {
        VStack {
            if isEditing && !cards.isReadOnly {
                Button(action: editLayout) { Text("Edit layout", bundle: .module) }
            }
            if let failure {
                TCGInlineError(failure)
                Button {
                    Task { await load(force: true) }
                } label: {
                    Text("Retry", bundle: .module)
                }
            }
            if let pageID = collection.pages.first?.id, let slots = page?.slots {
                CollectionDisplayGrid(
                    collection: collection,
                    pageID: pageID,
                    slots: slots,
                    ownedCards: page?.cards ?? [],
                    wishlistCards: page?.wishlist ?? []
                ) {
                    selection = $0
                }
            } else if failure == nil {
                ProgressView()
            }
        }
        .padding()
        .navigationTitle(collection.name)
        .task(id: collection.revision) { await load(force: false) }
        .sheet(item: $selection) { selection in
            if !cards.isReadOnly && (isEditing || selection.card == nil) {
                CollectionSlotEditor(collection: collection, selection: selection, collections: collections)
            } else if let card = selection.card {
                TCGCardDetailScreen(model: .init(card: card))
            }
        }
    }

    private func load(force: Bool) async {
        guard let id = collection.pages.first?.id else { return }
        let result = await collections.page(id, using: cards, force: force)
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let result):
            page = result
            failure = nil
        case .failure(let error):
            failure = error.localizedDescription
        }
    }
}

struct CollectionDisplayGrid: View {
    private struct Slot: Identifiable {
        let value: BinderSlot
        var id: String { value.id?.uuidString ?? "\(value.row):\(value.column)" }
    }

    let collection: CardBinderCollection
    let pageID: UUID
    let slots: [BinderSlot]
    let ownedCards: [CardWithPrice]
    let wishlistCards: [WishlistSlotPreview]
    let select: (BinderSlotSelection) -> Void

    var body: some View {
        GeometryReader { proxy in
            layout(width: proxy.size.width)
        }
    }

    private func layout(width: CGFloat) -> some View {
        let gap: CGFloat = 6
        let columns = CGFloat(collection.columns)
        let tile = min(140, max(44, (width - (columns - 1) * gap) / columns))
        let height = (tile * BinderPageMetrics.slotHeightToWidthRatio).rounded(.down)
        let owned = Dictionary(uniqueKeysWithValues: ownedCards.map { ($0.card.id, $0) })
        let wishlist = Dictionary(uniqueKeysWithValues: wishlistCards.map { ($0.key, $0) })
        let slotsByRow = Dictionary(grouping: slots, by: \.row)
        return ScrollView([.vertical, .horizontal]) {
            LazyVStack(spacing: gap) {
                ForEach(1...collection.rows, id: \.self) { row in
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        ForEach((slotsByRow[row] ?? []).map(Slot.init)) { item in
                            let slot = item.value
                            let card = slot.cardID.flatMap { owned[$0] }
                            let position = BinderPosition(pageID: pageID, row: slot.row, column: slot.column)
                            BinderSlotView(
                                content: .init(
                                    position: position,
                                    slot: slot,
                                    card: card,
                                    width: tile,
                                    wishlist: slot.wishlistPrintingKey.flatMap { wishlist[$0] }
                                ),
                                select: { select(.init(position: position, card: card, slot: slot)) }
                            )
                            .offset(x: CGFloat(slot.column - 1) * (tile + gap) / 2)
                        }
                    }
                    .frame(width: columns * (tile + gap) - gap, height: height)
                }
            }
            .frame(minWidth: width)
        }
    }

}
