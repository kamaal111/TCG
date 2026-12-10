import SwiftUI

public struct TCGCollectionRows<Item, ID: Hashable, Row: View, EmptyContent: View>: View {
    private let items: [Item]
    private let id: KeyPath<Item, ID>
    private let onDelete: ((IndexSet) -> Void)?
    private let loadingTitle: Text?
    private let emptyContent: EmptyContent?
    private let row: (Item) -> Row

    public init(
        items: [Item],
        id: KeyPath<Item, ID>,
        onDelete: ((IndexSet) -> Void)?,
        loadingTitle: Text?,
        emptyContent: EmptyContent?,
        @ViewBuilder row: @escaping (Item) -> Row
    ) {
        self.items = items
        self.id = id
        self.onDelete = onDelete
        self.loadingTitle = loadingTitle
        self.emptyContent = emptyContent
        self.row = row
    }

    public init(
        items: [Item],
        id: KeyPath<Item, ID>,
        onDelete: ((IndexSet) -> Void)?,
        emptyContent: EmptyContent?,
        @ViewBuilder row: @escaping (Item) -> Row
    ) {
        self.init(items: items, id: id, onDelete: onDelete, loadingTitle: nil, emptyContent: emptyContent, row: row)
    }

    public init(
        items: [Item],
        id: KeyPath<Item, ID>,
        onDelete: ((IndexSet) -> Void)?,
        @ViewBuilder row: @escaping (Item) -> Row
    ) where EmptyContent == EmptyView {
        self.init(items: items, id: id, onDelete: onDelete, emptyContent: nil, row: row)
    }

    public init(
        items: [Item],
        id: KeyPath<Item, ID>,
        loadingTitle: Text?,
        @ViewBuilder row: @escaping (Item) -> Row
    ) where EmptyContent == EmptyView {
        self.init(items: items, id: id, onDelete: nil, loadingTitle: loadingTitle, emptyContent: nil, row: row)
    }

    public init(items: [Item], @ViewBuilder row: @escaping (Item) -> Row)
    where Item: Identifiable, ID == Item.ID, EmptyContent == EmptyView {
        self.init(items: items, emptyContent: nil, row: row)
    }

    public init(items: [Item], emptyContent: EmptyContent?, @ViewBuilder row: @escaping (Item) -> Row)
    where Item: Identifiable, ID == Item.ID {
        self.init(items: items, id: \.id, onDelete: nil, emptyContent: emptyContent, row: row)
    }

    public init(
        items: [Item],
        loadingTitle: Text?,
        emptyContent: EmptyContent?,
        @ViewBuilder row: @escaping (Item) -> Row
    ) where Item: Identifiable, ID == Item.ID {
        self.init(
            items: items,
            id: \.id,
            onDelete: nil,
            loadingTitle: loadingTitle,
            emptyContent: emptyContent,
            row: row
        )
    }

    public var body: some View {
        if items.isEmpty, let loadingTitle {
            TCGListLoadingRow(title: loadingTitle)
        } else if items.isEmpty, let emptyContent {
            TCGCollectionEmptyContent { emptyContent }
        } else {
            #if os(macOS)
                rows
            #else
                rows.onDelete(perform: onDelete)
            #endif
        }
    }

    private var rows: some DynamicViewContent {
        ForEach(items, id: id) { item in
            row(item)
                .tcgCollectionListRow()
                #if os(iOS)
                    .listRowInsets(
                        item[keyPath: id] == items.first?[keyPath: id]
                            ? EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)
                            : nil
                    )
                #endif
        }
    }
}
