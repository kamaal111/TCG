import SwiftUI
import TCGClient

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
        NavigationStack {
            Form {
                DisplayLayoutControls(draft: $draft)
            }
            .navigationTitle(Text("Edit layout", bundle: .module))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        Text("Save", bundle: .module)
                    }
                    .disabled(!draft.fits || collections.isWorking)
                }
            }
        }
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
