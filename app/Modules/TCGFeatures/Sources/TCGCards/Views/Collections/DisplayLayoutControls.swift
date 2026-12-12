import SwiftUI
import TCGClient
import TCGCollectionsCore

struct DisplayLayoutControls: View {
    private enum Metrics {
        static let gridSpacing: CGFloat = 4
        static let minimumGridHeight: CGFloat = 100
        static let maximumGridHeight: CGFloat = 230
        static let slotControlSize: CGFloat = 44
    }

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
            Grid(horizontalSpacing: Metrics.gridSpacing, verticalSpacing: Metrics.gridSpacing) {
                ForEach(1...draft.rows, id: \.self) { row in
                    GridRow {
                        ForEach(draft.slotColumns, id: \.self) { column in
                            control(row: row, column: column)
                        }
                    }
                }
            }
        }
        .frame(minHeight: Metrics.minimumGridHeight, maxHeight: Metrics.maximumGridHeight)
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
                .frame(width: Metrics.slotControlSize, height: Metrics.slotControlSize)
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
