import SwiftUI
import TCGClient

struct DisplayLayoutControls: View {
    @Binding var draft: DisplayLayoutDraft
    @State private var moving: BinderSlot?

    var body: some View {
        Stepper(value: $draft.columns, in: 1...BinderLayout.maximumDimension) {
            Text("Columns: \(draft.columns)", bundle: .module)
        }
        Stepper(value: $draft.rows, in: 1...BinderLayout.maximumDimension) {
            Text("Rows: \(draft.rows)", bundle: .module)
        }
        if moving != nil { Text("Choose a destination for the slot", bundle: .module) }
        ScrollView([.horizontal, .vertical]) {
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                ForEach(1...draft.rows, id: \.self) { row in
                    GridRow {
                        ForEach(1...(draft.columns * 2 - 1), id: \.self) { column in
                            control(row: row, column: column)
                        }
                    }
                }
            }
        }
        .frame(minHeight: 100, maxHeight: 230)
    }

    private func control(row: Int, column: Int) -> some View {
        let slot = draft.slot(row: row, column: column)
        return Button {
            if let moving {
                draft.move(moving, row: row, column: column)
                self.moving = nil
            } else {
                if let slot, !draft.canToggle(row: row, column: column) {
                    moving = slot
                } else {
                    draft.toggle(row: row, column: column)
                }
            }
        } label: {
            Image(systemName: slot == nil ? "plus.circle" : "rectangle.fill")
                .foregroundStyle(
                    moving != nil && slot == moving ? Color.accentColor : Color.primary
                )
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless)
        .disabled(
            moving.map { !draft.canMove($0, row: row, column: column) }
                ?? (slot == nil && !draft.canToggle(row: row, column: column))
        )
        .contextMenu {
            if let slot {
                Button {
                    moving = slot
                } label: {
                    Text("Move slot", bundle: .module)
                }
            }
        }
        .accessibilityLabel(
            slot == nil ? Text("Add slot", bundle: .module) : Text("Remove slot", bundle: .module)
        )
        .accessibilityAction(named: Text("Move slot", bundle: .module)) {
            if let slot { moving = slot }
        }
        .accessibilityValue(Text("Row \(row), column \(column)", bundle: .module))
    }
}

struct DisplayLayoutEditor: View {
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
        .frame(minWidth: 320, minHeight: 330)
    }

    private func save() async {
        var updated = collection
        updated.columns = draft.columns
        updated.rows = draft.rows
        updated.pages = [draft.page]
        if await collections.save(updated, using: cards) { dismiss() }
    }
}
