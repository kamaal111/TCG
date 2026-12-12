import SwiftUI
import TCGCardsCore
import TCGClient
import TCGDesignSystem

struct TCGCardTagsScreen: View {
    @Environment(TCGCards.self) private var cards
    @Environment(\.dismiss) private var dismiss
    @State private var tags: [CardFormTag]
    @State private var isSaving = false
    @State private var error: TCGCardsOperationError?
    private let card: Card

    init(card: Card) {
        self.card = card
        _tags = State(initialValue: card.tags.map(CardFormTag.existing))
    }

    var body: some View {
        Form {
            Text(verbatim: card.name).font(.headline)
            CardTagEditorFields(tags: $tags, hasError: hasTagError)
            if let message = error?.errorDescription { TCGInlineError(message) }
        }
        .padding()
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
        #if os(macOS)
            .frame(width: 440, height: 360)
        #endif
        .tcgSheet(
            Text("Tags", bundle: .module),
            closeLabel: Text("Cancel", bundle: .module),
            closeDisabled: isSaving,
            onClose: nil
        ) {
            Button {
                Task { await save() }
            } label: {
                Text("Save", bundle: .module)
            }
            .disabled(isSaving || tags == card.tags.map(CardFormTag.existing))
        }
    }

    private var hasTagError: Bool {
        guard let error, case .validation = error else { return false }
        return true
    }

    private func save() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        switch await cards.saveCardTags(id: card.id, selections: tags.map(\.selection)) {
        case .success: dismiss()
        case .failure(let failure): error = failure
        }
    }
}
