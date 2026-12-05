import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGWishlist

struct CollectionSlotEditor: View {
    private enum Metrics {
        static let minimumSheetSize = CGSize(width: 310, height: 240)
    }

    private enum Update {
        case keep
        case clear
        case place(CollectionSlotCardPicker.Choice)
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.tcgWishlist) private var wishlist
    @Environment(TCGCards.self) private var cards
    let collection: CardBinderCollection
    let selection: BinderSlotSelection
    let collections: TCGCollections
    @State private var label = ""
    @State private var picker: CollectionSlotCardPicker.Source?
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
                .disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).count > BinderSlot.maximumLabelLength)
                Button {
                    picker = .owned
                } label: {
                    CollectionSlotCardPicker.Source.owned.title
                }
                if wishlist != nil {
                    Button {
                        picker = .wishlist
                    } label: {
                        CollectionSlotCardPicker.Source.wishlist.title
                    }
                }
                if selection.slot?.cardID != nil || selection.slot?.wishlistPrintingKey != nil {
                    Button(role: .destructive) {
                        Task { await save(.clear) }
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
        .frame(minWidth: Metrics.minimumSheetSize.width, minHeight: Metrics.minimumSheetSize.height)
        .onAppear { label = selection.slot?.label ?? "" }
        .sheet(item: $picker, onDismiss: finishPicker) { kind in
            if kind == .owned && collection.kind.layoutStyle == .binder {
                FullCollectionLayoutView(collection: collection, collections: collections) { full in
                    BinderSlotEditor(
                        model: .init(collection: full, position: selection.position, card: selection.card),
                        collections: collections,
                        onSaved: completePicker
                    )
                }
            } else {
                CollectionSlotCardPicker(source: kind) { choice in
                    await save(.place(choice))
                }
            }
        }
    }

    private func finishPicker() {
        if pickerSaved { dismiss() }
    }

    private func completePicker() {
        pickerSaved = true
        picker = nil
    }

    private func save(_ update: Update) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let current = selection.slot
        let content: (cardID: UUID?, wishlistKey: String?, quantity: Int) =
            switch update {
            case .place(.owned(let id)): (id, nil, BinderSlot.unallocatedQuantity)
            case .place(.wishlist(let key)): (nil, key, BinderSlot.unallocatedQuantity)
            case .clear: (nil, nil, BinderSlot.unallocatedQuantity)
            case .keep:
                (current?.cardID, current?.wishlistPrintingKey, current?.quantity ?? BinderSlot.unallocatedQuantity)
            }
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let position = selection.position
        let slot = BinderSlot(
            row: position.row,
            column: position.column,
            cardID: content.cardID,
            quantity: content.quantity,
            id: current?.id,
            label: text.isEmpty ? nil : text,
            wishlistPrintingKey: content.wishlistKey
        )
        if await collections.saveSlot(slot, at: position, in: collection, using: cards) {
            if picker == nil {
                dismiss()
            } else {
                completePicker()
            }
        } else {
            picker = nil
            failure = collections.error?.localizedDescription
        }
    }
}
