import SwiftUI

public struct TCGCollectionListSection<Content: View, Header: View, PageID: Hashable>: View {
    private let pagination: TCGCollectionPagination<PageID>?
    private let content: Content
    private let header: Header

    public init<Item>(
        data: TCGCollectionListData<Item, PageID>,
        @ViewBuilder content: ([Item]) -> Content,
        @ViewBuilder header: () -> Header
    ) {
        self.pagination = data.pagination
        self.content = content(data.items)
        self.header = header()
    }

    public var body: some View {
        Section {
            content
            if let pagination {
                TCGCollectionPaginationContent(pagination: pagination)
            }
        } header: {
            header
        }
    }
}
