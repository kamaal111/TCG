import Foundation

package struct BinderPosition: Identifiable, Hashable, Codable, Sendable {
    package let pageID: UUID
    package let row: Int
    package let column: Int
    package var id: Self { self }

    package init(pageID: UUID, row: Int, column: Int) {
        self.pageID = pageID
        self.row = row
        self.column = column
    }
}
