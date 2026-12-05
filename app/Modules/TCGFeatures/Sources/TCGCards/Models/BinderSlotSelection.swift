import TCGClient

struct BinderSlotSelection: Identifiable {
    let position: BinderPosition
    let card: CardWithPrice?
    var slot: BinderSlot? = nil
    var id: BinderPosition { position }
}
