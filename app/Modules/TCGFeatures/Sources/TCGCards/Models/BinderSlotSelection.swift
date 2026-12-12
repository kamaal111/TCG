import TCGClient
import TCGCollectionsCore

struct BinderSlotSelection: Identifiable {
    let position: BinderPosition
    let card: CardWithPrice?
    let slot: BinderSlot?
    var id: BinderPosition { position }
}
