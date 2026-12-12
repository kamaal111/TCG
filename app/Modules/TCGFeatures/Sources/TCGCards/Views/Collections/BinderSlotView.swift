import SwiftUI
import TCGClient
import TCGCollectionsCore
import TCGDesignSystem

struct BinderSlotView: View {
    @Environment(TCGCards.self) private var cards: TCGCards?
    @Environment(\.isEditingCollection) private var isEditingCollection

    private enum Metrics {
        static let badgePadding: CGFloat = 4
        static let borderOpacity = 0.3
        static let borderWidth: CGFloat = 1
        static let emptySlotDash: [CGFloat] = [4]
    }

    struct Content {
        let position: BinderPosition
        let slot: BinderSlot?
        let card: CardWithPrice?
        let width: CGFloat
        let wishlist: WishlistSlotPreview?
    }

    struct Arrangement {
        let payload: BinderSlotDragPayload?
        let interactionSession: BinderInteractionSession
        let moveSlot: (BinderSlotDragPayload, BinderPosition) -> Bool
    }

    let content: Content
    let arrangement: Arrangement?
    let select: () -> Void
    @State private var isTargeted = false

    var body: some View {
        draggableSlot
            .dropDestination(for: BinderSlotDragPayload.self) { items, _ in
                guard let arrangement else { return false }
                guard items.count == 1, let payload = items.first else { return false }
                arrangement.interactionSession.end()
                return arrangement.moveSlot(payload, content.position)
            } isTargeted: {
                isTargeted = $0
            }
            .overlay {
                if arrangement != nil && isTargeted {
                    Rectangle().strokeBorder(.tint, lineWidth: 3).allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder
    private var draggableSlot: some View {
        if let arrangement, let dragPayload = arrangement.payload {
            slotButton.onDrag {
                guard let data = try? JSONEncoder().encode(dragPayload) else { return NSItemProvider() }
                arrangement.interactionSession.payload = dragPayload
                let provider = NSItemProvider()
                provider.registerDataRepresentation(
                    forTypeIdentifier: BinderSlotDragPayload.contentType.identifier,
                    visibility: .ownProcess
                ) { completion in
                    completion(data, nil)
                    return nil
                }
                return provider
            }
        } else {
            slotButton
        }
    }

    private var slotButton: some View {
        Button(action: select) {
            ZStack(alignment: .bottomTrailing) {
                Rectangle().fill(.background)
                if let card = content.card {
                    CardImageView(url: card.imageURL, size: CGSize(width: content.width, height: height))
                    if card.imageURL == nil {
                        Text(verbatim: card.card.name).font(.caption).padding(Metrics.badgePadding)
                    }
                    if let quantity = content.slot?.quantity, quantity > 0 {
                        Text("×\(quantity)")
                            .font(.caption.bold())
                            .padding(Metrics.badgePadding)
                            .background(.regularMaterial, in: Capsule())
                    }
                } else if let printing = content.wishlist {
                    ChecklistCardArtwork(imageURL: printing.imageURL, owned: false)
                    VStack(alignment: .trailing) {
                        if printing.imageURL == nil { Text(verbatim: printing.name) }
                        if let home = printing.ownedIn {
                            Text("Owned in \(home)", bundle: .module)
                        } else {
                            Text("Missing", bundle: .module)
                        }
                    }
                    .font(.caption)
                    .padding(Metrics.badgePadding)
                    .background(.regularMaterial, in: Capsule())
                } else if let label = content.slot?.label {
                    Text(verbatim: label)
                        .font(.caption)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if content.slot?.cardID != nil {
                    if cards?.isReadOnly == true {
                        Image(systemName: "photo.badge.exclamationmark")
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(Text("Card unavailable offline", bundle: .module))
                    } else {
                        ProgressView()
                    }
                } else {
                    Image(systemName: "plus")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .overlay(alignment: .topLeading) {
                if let label = content.slot?.label, content.slot?.cardID != nil || content.wishlist != nil {
                    Text(verbatim: label)
                        .font(.caption)
                        .padding(Metrics.badgePadding)
                        .background(.regularMaterial, in: Capsule())
                }
            }
            .frame(width: content.width, height: height)
            .overlay(
                Rectangle()
                    .strokeBorder(
                        .secondary.opacity(Metrics.borderOpacity),
                        style: StrokeStyle(
                            lineWidth: Metrics.borderWidth,
                            dash: content.slot == nil ? Metrics.emptySlotDash : []
                        )
                    )
            )
        }
        .buttonStyle(.plain)
        .help(helpText)
        .disabled(content.slot?.cardID != nil && content.card == nil)
        .accessibilityValue(
            Text(verbatim: content.card?.card.name ?? content.wishlist?.name ?? content.slot?.label ?? "")
        )
        .accessibilityLabel(
            Text(
                "Row \(content.position.row), column \(content.position.column), \(content.slot?.quantity ?? 0) copies",
                bundle: .module
            )
        )
    }

    private var height: CGFloat { (content.width * BinderPageMetrics.slotHeightToWidthRatio).rounded(.down) }

    private var helpText: Text {
        if content.slot == nil {
            Text("Place cards in this slot", bundle: .module)
        } else if isEditingCollection {
            Text("Edit slot contents", bundle: .module)
        } else {
            Text("Card details", bundle: .module)
        }
    }
}
