import SwiftUI
import TCGClient
import TCGCollectionsCore

struct BinderPageView: View {
    private enum Metrics {
        static let backgroundOpacity = 0.3
        static let cornerRadius: CGFloat = 12
    }

    struct Content {
        let collection: CardBinderCollection
        let page: BinderPage
        let cards: [CardWithPrice]
        let slotWidth: CGFloat
        let wishlist: [WishlistSlotPreview]
    }

    let content: Content

    private struct Position: Hashable {
        let row: Int
        let column: Int
    }

    private var slotsByPosition: [Position: BinderSlot] {
        Dictionary(uniqueKeysWithValues: content.page.slots.map { (Position(row: $0.row, column: $0.column), $0) })
    }

    private var cardsByID: [UUID: CardWithPrice] {
        Dictionary(uniqueKeysWithValues: content.cards.map { ($0.card.id, $0) })
    }

    let selectSlot: (BinderSlotSelection) -> Void
    let canArrange: Bool
    let interactionSession: BinderInteractionSession
    let moveSlot: (BinderSlotDragPayload, BinderPosition) -> Bool
    let navigate: (BinderPageDirection) -> Void
    @State private var scrollEdges = BinderScrollEdges()

    private var wishlistByKey: [String: WishlistSlotPreview] {
        Dictionary(uniqueKeysWithValues: content.wishlist.map { ($0.key, $0) })
    }

    var body: some View {
        ScrollView([.horizontal, .vertical]) { [slotsByPosition, cardsByID, wishlistByKey] in
            LazyVStack(spacing: BinderPageMetrics.slotSpacing) {
                ForEach(1..<(content.collection.rows + 1), id: \.self) { row in
                    LazyHStack(spacing: BinderPageMetrics.slotSpacing) {
                        ForEach(1..<(content.collection.columns + 1), id: \.self) { column in
                            slot(
                                position: BinderPosition(pageID: content.page.id, row: row, column: column),
                                slots: slotsByPosition,
                                cards: cardsByID,
                                wishlist: wishlistByKey
                            )
                        }
                    }
                }
            }
            .padding(BinderPageMetrics.pagePadding)
        }
        .onScrollGeometryChange(for: BinderScrollEdges.self) { geometry in
            BinderScrollEdges(
                leading: geometry.contentOffset.x <= -geometry.contentInsets.leading + 1,
                trailing: geometry.contentOffset.x + geometry.containerSize.width
                    >= geometry.contentSize.width + geometry.contentInsets.trailing - 1
            )
        } action: { _, edges in
            scrollEdges = edges
        }
        .background {
            BinderSwipeNavigationBridge(edges: scrollEdges, interactionSession: interactionSession, navigate: navigate)
        }
        .background(
            .quaternary.opacity(Metrics.backgroundOpacity),
            in: RoundedRectangle(cornerRadius: Metrics.cornerRadius)
        )
    }

    private func slot(
        position: BinderPosition,
        slots: [Position: BinderSlot],
        cards: [UUID: CardWithPrice],
        wishlist: [String: WishlistSlotPreview]
    ) -> BinderSlotView {
        let item = slots[Position(row: position.row, column: position.column)]
        let card = item?.cardID.flatMap { cards[$0] }
        let preview = item?.wishlistPrintingKey.flatMap { wishlist[$0] }
        let arrangement: BinderSlotView.Arrangement? =
            if canArrange {
                BinderSlotView.Arrangement(
                    payload: payload(slot: item, card: card, position: position),
                    interactionSession: interactionSession,
                    moveSlot: moveSlot
                )
            } else {
                nil
            }
        return BinderSlotView(
            content: .init(position: position, slot: item, card: card, width: content.slotWidth, wishlist: preview),
            arrangement: arrangement,
            select: { selectSlot(.init(position: position, card: card, slot: item)) }
        )
    }

    private func payload(slot: BinderSlot?, card: CardWithPrice?, position: BinderPosition) -> BinderSlotDragPayload? {
        guard card != nil else { return nil }
        guard let slot, let cardID = slot.cardID else { return nil }
        return BinderSlotDragPayload(
            collectionID: content.collection.id,
            revision: content.collection.revision,
            source: position,
            cardID: cardID,
            quantity: slot.quantity
        )
    }
}
