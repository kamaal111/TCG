import SwiftUI
import TCGClient
import TCGCollectionsCore
import TCGDesignSystem

struct DisplayLayoutEditor: View {
    private enum Metrics {
        static let minimumSheetSize = CGSize(width: 320, height: 330)
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(TCGCards.self) private var cards
    let collection: CardBinderCollection
    let collections: TCGCollections
    @State var draft: DisplayLayoutDraft

    var body: some View {
        Form {
            DisplayLayoutControls(draft: $draft)
        }
        .formStyle(.grouped)
        .tcgSheet(
            Text("Edit layout", bundle: .module),
            closeLabel: Text("Cancel", bundle: .module),
            closeDisabled: collections.isWorking,
            onClose: nil
        ) {
            TCGSheetSubmitButton(
                title: Text("Save", bundle: .module),
                isSubmitting: collections.isWorking,
                canSubmit: draft.fits
            ) {
                Task { await save() }
            }
        }
        .interactiveDismissDisabled(collections.isWorking)
        .frame(minWidth: Metrics.minimumSheetSize.width, minHeight: Metrics.minimumSheetSize.height)
    }

    private func save() async {
        var updated = collection
        updated.columns = draft.columns
        updated.rows = draft.rows
        updated.pages = [draft.page]
        if await collections.save(updated, using: cards) { dismiss() }
    }
}
