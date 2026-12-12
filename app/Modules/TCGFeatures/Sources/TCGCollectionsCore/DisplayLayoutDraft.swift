import Foundation
import TCGClient

package struct DisplayLayoutDraft {
    package static let slotColumnsPerCard = 2

    package enum Shape: String, CaseIterable {
        case square
        case diamond
        case custom
    }

    package var columns: Int
    package var rows: Int
    package private(set) var page: BinderPage

    package init(shape: Shape) {
        let preset: (columns: Int, rows: Int, positions: [(row: Int, column: Int)]) =
            switch shape {
            case .square: (2, 2, [(1, 1), (1, 3), (2, 1), (2, 3)])
            case .diamond: (2, 3, [(1, 2), (2, 1), (2, 3), (3, 2)])
            case .custom: (3, 3, [(1, 1)])
            }
        columns = preset.columns
        rows = preset.rows
        page = BinderPage(
            id: UUID(),
            slots: preset.positions.map { Self.emptySlot(row: $0.row, column: $0.column) }
        )
    }

    package init(collection: CardBinderCollection, page: BinderPage) {
        columns = collection.columns
        rows = collection.rows
        self.page = page
    }

    package func slot(row: Int, column: Int) -> BinderSlot? {
        page.slots.first { $0.row == row && $0.column == column }
    }

    package func canToggle(row: Int, column: Int) -> Bool {
        if let existing = slot(row: row, column: column) {
            return existing.cardID == nil && existing.wishlistPrintingKey == nil && existing.label == nil
        }
        return hasSpace(row: row, column: column, ignoring: nil)
    }

    package mutating func toggle(row: Int, column: Int) {
        guard canToggle(row: row, column: column) else { return }
        if let index = page.slots.firstIndex(where: { $0.row == row && $0.column == column }) {
            page.slots.remove(at: index)
        } else {
            page.slots.append(Self.emptySlot(row: row, column: column))
        }
    }

    package func canMove(_ slot: BinderSlot, row: Int, column: Int) -> Bool {
        hasSpace(row: row, column: column, ignoring: slot)
    }

    package mutating func move(_ slot: BinderSlot, row: Int, column: Int) {
        guard canMove(slot, row: row, column: column) else { return }
        guard let index = page.slots.firstIndex(of: slot) else { return }
        page.slots[index] = slot.placed(row: row, column: column)
    }

    package var slotColumns: ClosedRange<Int> { 1...((columns - 1) * Self.slotColumnsPerCard + 1) }

    package var fits: Bool {
        !page.slots.isEmpty && page.slots.allSatisfy { $0.row <= rows && slotColumns.contains($0.column) }
    }

    private func hasSpace(row: Int, column: Int, ignoring ignored: BinderSlot?) -> Bool {
        !page.slots.contains { existing in
            existing != ignored && existing.row == row && abs(existing.column - column) < Self.slotColumnsPerCard
        }
    }

    private static func emptySlot(row: Int, column: Int) -> BinderSlot {
        BinderSlot(
            row: row,
            column: column,
            cardID: nil,
            quantity: BinderSlot.unallocatedQuantity,
            id: UUID(),
            label: nil,
            wishlistPrintingKey: nil
        )
    }
}
