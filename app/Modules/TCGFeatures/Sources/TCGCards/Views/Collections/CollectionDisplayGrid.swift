import SwiftUI
import TCGClient
import TCGCollectionsCore

struct CollectionDisplayGrid: View {
    private enum Metrics {
        static let slotSpacing: CGFloat = 6
        static let maximumSlotWidth: CGFloat = 140
    }

    private struct Slot: Identifiable {
        let value: BinderSlot
        let position: BinderPosition
        let card: CardWithPrice?
        let wishlist: WishlistSlotPreview?

        var id: String { value.id?.uuidString ?? "\(value.row):\(value.column)" }
        var selection: BinderSlotSelection { .init(position: position, card: card, slot: value) }
    }

    let collection: CardBinderCollection
    let pageID: UUID
    let slots: [BinderSlot]
    let ownedCards: [CardWithPrice]
    let wishlistCards: [WishlistSlotPreview]
    let select: (BinderSlotSelection) -> Void

    private var columns: CGFloat { CGFloat(collection.columns) }

    private var slotsByRow: [Int: [Slot]] {
        let owned = Dictionary(uniqueKeysWithValues: ownedCards.map { ($0.card.id, $0) })
        let wishlist = Dictionary(uniqueKeysWithValues: wishlistCards.map { ($0.key, $0) })
        return Dictionary(
            grouping: slots.map { slot in
                Slot(
                    value: slot,
                    position: BinderPosition(pageID: pageID, row: slot.row, column: slot.column),
                    card: slot.cardID.flatMap { owned[$0] },
                    wishlist: slot.wishlistPrintingKey.flatMap { wishlist[$0] }
                )
            },
            by: \.value.row
        )
    }

    var body: some View {
        GeometryReader { [slotsByRow] proxy in
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(spacing: Metrics.slotSpacing) {
                    ForEach(1...collection.rows, id: \.self) { row in
                        ZStack(alignment: .topLeading) {
                            Color.clear
                            ForEach(slotsByRow[row] ?? []) { slot in
                                BinderSlotView(
                                    content: .init(
                                        position: slot.position,
                                        slot: slot.value,
                                        card: slot.card,
                                        width: slotWidth(in: proxy.size.width),
                                        wishlist: slot.wishlist
                                    ),
                                    arrangement: nil,
                                    select: { select(slot.selection) }
                                )
                                .offset(
                                    x: slotOffset(column: slot.value.column, width: slotWidth(in: proxy.size.width))
                                )
                            }
                        }
                        .frame(
                            width: rowWidth(slotWidth: slotWidth(in: proxy.size.width)),
                            height: (slotWidth(in: proxy.size.width) * BinderPageMetrics.slotHeightToWidthRatio)
                                .rounded(.down)
                        )
                    }
                }
                .frame(minWidth: proxy.size.width)
            }
        }
    }

    private func slotWidth(in width: CGFloat) -> CGFloat {
        let widthPerColumn = (width - (columns - 1) * Metrics.slotSpacing) / columns
        return min(Metrics.maximumSlotWidth, max(BinderPageMetrics.minimumSlotWidth, widthPerColumn))
    }

    private func rowWidth(slotWidth: CGFloat) -> CGFloat {
        columns * (slotWidth + Metrics.slotSpacing) - Metrics.slotSpacing
    }

    private func slotOffset(column: Int, width: CGFloat) -> CGFloat {
        let slotColumnWidth = (width + Metrics.slotSpacing) / CGFloat(DisplayLayoutDraft.slotColumnsPerCard)
        return CGFloat(column - 1) * slotColumnWidth
    }
}
