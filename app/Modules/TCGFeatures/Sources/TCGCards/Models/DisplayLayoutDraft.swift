import Foundation
import TCGClient

struct DisplayLayoutDraft {
    enum Shape: String, CaseIterable {
        case square
        case diamond
        case custom
    }

    var columns: Int
    var rows: Int
    var page: BinderPage

    init(shape: Shape) {
        let positions: [(Int, Int)]
        switch shape {
        case .square:
            (columns, rows) = (2, 2)
            positions = [(1, 1), (1, 3), (2, 1), (2, 3)]
        case .diamond:
            (columns, rows) = (2, 3)
            positions = [(1, 2), (2, 1), (2, 3), (3, 2)]
        case .custom:
            (columns, rows) = (3, 3)
            positions = [(1, 1)]
        }
        page = BinderPage(id: UUID(), slots: positions.map { BinderSlot(row: $0.0, column: $0.1, id: UUID()) })
    }

    init(collection: CardBinderCollection, page: BinderPage) {
        columns = collection.columns
        rows = collection.rows
        self.page = page
    }

    func slot(row: Int, column: Int) -> BinderSlot? {
        page.slots.first { $0.row == row && $0.column == column }
    }

    func canToggle(row: Int, column: Int) -> Bool {
        if let existing = slot(row: row, column: column) {
            return existing.cardID == nil && existing.wishlistPrintingKey == nil && existing.label == nil
        }
        return slot(row: row, column: column - 1) == nil && slot(row: row, column: column + 1) == nil
    }

    mutating func toggle(row: Int, column: Int) {
        guard canToggle(row: row, column: column) else { return }
        if let index = page.slots.firstIndex(where: { $0.row == row && $0.column == column }) {
            page.slots.remove(at: index)
        } else {
            page.slots.append(BinderSlot(row: row, column: column, id: UUID()))
        }
    }

    func canMove(_ slot: BinderSlot, row: Int, column: Int) -> Bool {
        !page.slots.contains { existing in
            existing != slot && existing.row == row && abs(existing.column - column) < 2
        }
    }

    mutating func move(_ slot: BinderSlot, row: Int, column: Int) {
        guard canMove(slot, row: row, column: column) else { return }
        guard let index = page.slots.firstIndex(of: slot) else { return }
        page.slots[index] = slot.placed(row: row, column: column)
    }

    var fits: Bool {
        !page.slots.isEmpty && page.slots.allSatisfy { $0.row <= rows && $0.column <= columns * 2 - 1 }
    }
}
