import SwiftUI

public struct TCGCollectionSearch<HelpContent: View> {
    let query: Binding<String>
    let prompt: Text
    let focus: FocusState<Bool>.Binding?
    let help: TCGCollectionSearchHelp<HelpContent>
    let onSubmit: (@MainActor () async -> Void)?

    public init(query: Binding<String>, help: TCGCollectionSearchHelp<HelpContent>) {
        self.init(
            query: query,
            prompt: Text("Search cards", bundle: .module),
            focus: nil,
            help: help,
            onSubmit: nil
        )
    }

    public init(
        query: Binding<String>,
        prompt: Text,
        focus: FocusState<Bool>.Binding?,
        help: TCGCollectionSearchHelp<HelpContent>,
        onSubmit: (@MainActor () async -> Void)?
    ) {
        self.query = query
        self.prompt = prompt
        self.focus = focus
        self.help = help
        self.onSubmit = onSubmit
    }
}

public struct TCGCollectionListData<Item, PageID: Hashable> {
    public let items: [Item]
    let pagination: TCGCollectionPagination<PageID>?

    public var hasMoreItems: Bool { pagination?.hasContinuation == true }

    public init<ID: Hashable>(
        session: TCGCollectionListSession<Item, ID>,
        pagination: TCGCollectionPagination<PageID>
    ) {
        items = session.rows
        self.pagination = pagination
    }

    public init(items: [Item]) {
        self.items = items
        pagination = nil
    }
}

public struct TCGCollectionList<
    ExtraControls: View,
    Controls: View,
    Content: View,
    Alternate: View,
    HelpContent: View,
    PageID: Hashable
>: View {
    @FocusState private var defaultSearchFocus: Bool

    private let filterSpacing: CGFloat = 8
    private let title: Text?
    private let search: TCGCollectionSearch<HelpContent>?
    private let usesGridLayout: Bool
    private let hidesScrollBackground: Bool
    private let onRefresh: (@Sendable () async -> Void)?
    private let pagination: TCGCollectionPagination<PageID>?
    private let extraControls: ExtraControls?
    private let controls: Controls?
    private let content: Content
    private let alternate: Alternate?

    public init<Item>(
        title: Text?,
        search: TCGCollectionSearch<HelpContent>?,
        usesGridLayout: Bool,
        hidesScrollBackground: Bool,
        onRefresh: (@Sendable () async -> Void)?,
        data: TCGCollectionListData<Item, PageID>,
        @ViewBuilder controls: () -> Controls,
        @ViewBuilder content: ([Item]) -> Content
    ) where ExtraControls == EmptyView, Alternate == EmptyView {
        self.init(
            title: title,
            search: search,
            usesGridLayout: usesGridLayout,
            hidesScrollBackground: hidesScrollBackground,
            onRefresh: onRefresh,
            data: data,
            showsAlternate: false,
            extraControls: nil,
            controls: controls,
            content: content,
            alternate: { EmptyView() }
        )
    }

    public init<Item>(
        title: Text?,
        search: TCGCollectionSearch<HelpContent>?,
        usesGridLayout: Bool,
        hidesScrollBackground: Bool,
        onRefresh: (@Sendable () async -> Void)?,
        data: TCGCollectionListData<Item, PageID>,
        showsAlternate: Bool,
        extraControls: ExtraControls?,
        @ViewBuilder controls: () -> Controls,
        @ViewBuilder content: ([Item]) -> Content,
        @ViewBuilder alternate: () -> Alternate
    ) {
        self.init(
            title: title,
            search: search,
            usesGridLayout: usesGridLayout,
            hidesScrollBackground: hidesScrollBackground,
            onRefresh: onRefresh,
            pagination: data.pagination,
            showsAlternate: showsAlternate,
            extraControls: extraControls,
            controls: controls(),
            content: { content(data.items) },
            alternate: alternate
        )
    }

    private init(
        title: Text?,
        search: TCGCollectionSearch<HelpContent>?,
        usesGridLayout: Bool,
        hidesScrollBackground: Bool,
        onRefresh: (@Sendable () async -> Void)?,
        pagination: TCGCollectionPagination<PageID>?,
        showsAlternate: Bool,
        extraControls: ExtraControls?,
        controls: Controls?,
        @ViewBuilder content: () -> Content,
        @ViewBuilder alternate: () -> Alternate
    ) {
        self.title = title
        self.search = showsAlternate ? nil : search
        self.usesGridLayout = usesGridLayout
        self.hidesScrollBackground = hidesScrollBackground
        self.onRefresh = onRefresh
        self.pagination = pagination
        self.extraControls = extraControls
        self.controls = controls
        self.content = content()
        self.alternate = showsAlternate ? alternate() : nil
    }

    public init<Item>(
        title: Text?,
        usesGridLayout: Bool,
        hidesScrollBackground: Bool,
        onRefresh: (@Sendable () async -> Void)?,
        data: TCGCollectionListData<Item, PageID>,
        @ViewBuilder controls: () -> Controls,
        @ViewBuilder content: ([Item]) -> Content
    ) where ExtraControls == EmptyView, Alternate == EmptyView, HelpContent == EmptyView {
        self.init(
            title: title,
            search: nil,
            usesGridLayout: usesGridLayout,
            hidesScrollBackground: hidesScrollBackground,
            onRefresh: onRefresh,
            data: data,
            controls: controls,
            content: content
        )
    }

    public init<Item>(
        title: Text?,
        usesGridLayout: Bool,
        hidesScrollBackground: Bool,
        onRefresh: (@Sendable () async -> Void)?,
        data: TCGCollectionListData<Item, PageID>,
        @ViewBuilder content: ([Item]) -> Content
    ) where ExtraControls == EmptyView, Controls == EmptyView, Alternate == EmptyView, HelpContent == EmptyView {
        self.init(
            title: title,
            search: nil,
            usesGridLayout: usesGridLayout,
            hidesScrollBackground: hidesScrollBackground,
            onRefresh: onRefresh,
            pagination: data.pagination,
            showsAlternate: false,
            extraControls: nil,
            controls: nil,
            content: { content(data.items) },
            alternate: { EmptyView() }
        )
    }

    public init(
        title: Text?,
        search: TCGCollectionSearch<HelpContent>?,
        usesGridLayout: Bool,
        hidesScrollBackground: Bool,
        onRefresh: (@Sendable () async -> Void)?,
        @ViewBuilder controls: () -> Controls,
        @ViewBuilder content: () -> Content
    ) where ExtraControls == EmptyView, Alternate == EmptyView, PageID == Never {
        self.init(
            title: title,
            search: search,
            usesGridLayout: usesGridLayout,
            hidesScrollBackground: hidesScrollBackground,
            onRefresh: onRefresh,
            pagination: nil,
            showsAlternate: false,
            extraControls: nil,
            controls: controls(),
            content: content,
            alternate: { EmptyView() }
        )
    }

    public var body: some View {
        if let onRefresh {
            titledList.refreshable(action: onRefresh)
        } else {
            titledList
        }
    }

    private func searchField(_ search: TCGCollectionSearch<HelpContent>) -> some View {
        let focus = search.focus ?? $defaultSearchFocus
        return TCGSearchKeyboardScope(focus: focus) {
            TCGCollectionSearchField(search: search, focus: focus)
        }
    }

    @ViewBuilder
    private var titledList: some View {
        if let title {
            presentationWithControls.navigationTitle(title)
        } else {
            presentationWithControls
        }
    }

    @ViewBuilder
    private var presentationWithControls: some View {
        if let extraControls {
            VStack(spacing: 0) {
                extraControls
                presentation
            }
        } else {
            presentation
        }
    }

    @ViewBuilder
    private var presentation: some View {
        if let alternate {
            alternate
        } else {
            listWithSearch
        }
    }

    @ViewBuilder
    private var listWithSearch: some View {
        if let search {
            #if os(macOS)
                VStack(spacing: 0) {
                    searchField(search)
                        .padding(.horizontal, 24)
                        .padding(.top, 24)
                        .padding(.bottom, filterSpacing)
                    list
                }
            #else
                if #available(iOS 26, *) {
                    list.safeAreaBar(edge: .bottom, spacing: 0) {
                        bottomSearchBar(search)
                    }
                } else {
                    list.safeAreaInset(edge: .bottom, spacing: 0) {
                        bottomSearchBar(search)
                    }
                }
            #endif
        } else {
            list
        }
    }

    #if os(iOS)
        private func bottomSearchBar(_ search: TCGCollectionSearch<HelpContent>) -> some View {
            searchField(search)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        }
    #endif

    private var filters: some View {
        controls
            .environment(\.tcgCompactCollectionFilters, true)
            #if os(iOS)
                .buttonStyle(.borderless)
            #endif
    }

    @ViewBuilder
    private var list: some View {
        #if os(macOS)
            scrollView
        #else
            if usesGridLayout {
                scrollView
            } else {
                rowList
            }
        #endif
    }

    private var scrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: filterSpacing) {
                if controls != nil {
                    filters
                        #if os(iOS)
                            .padding(.horizontal, 16)
                        #endif
                }
                LazyVStack(alignment: .leading, spacing: scrollResultSpacing) {
                    results
                }
            }
            #if os(macOS)
                .padding([.horizontal, .bottom], 24)
                .padding(.top, search == nil ? 24 : 0)
            #else
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 28))
                .padding(.horizontal, 16)
                .padding(.vertical, 32)
            #endif
        }
        #if os(iOS)
            .background {
                if !hidesScrollBackground {
                    Color(uiColor: .systemGroupedBackground).ignoresSafeArea(edges: .bottom)
                }
            }
            .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
        #endif
    }

    private var scrollResultSpacing: CGFloat {
        #if os(macOS)
            16
        #else
            0
        #endif
    }

    #if os(iOS)
        private var rowList: some View {
            List {
                if controls != nil {
                    filters
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: filterSpacing, trailing: 16))
                        .listRowSeparator(.hidden)
                }
                results
            }
            .scrollContentBackground(hidesScrollBackground ? .hidden : .automatic)
        }
    #endif

    @ViewBuilder
    private var results: some View {
        content
        if let pagination {
            TCGCollectionPaginationContent(pagination: pagination)
        }
    }
}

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
                            ? EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16)
                            : nil
                    )
                #endif
        }
    }
}

public struct TCGCollectionEmptyContent<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        #if os(macOS)
            content.frame(maxWidth: .infinity, minHeight: 480)
        #else
            content.listRowSeparator(.hidden)
        #endif
    }
}

public struct TCGCollectionNoMatches: View {
    private let details: Text

    public init() {
        self.init(details: Text("Change your filters to see more cards.", bundle: .module))
    }

    public init(details: Text) {
        self.details = details
    }

    public var body: some View {
        ContentUnavailableView {
            Label {
                Text("No matching cards", bundle: .module)
            } icon: {
                Image(systemName: "line.3.horizontal.decrease")
            }
        } description: {
            details
        }
    }
}

extension View {
    public func tcgCollectionListRow() -> some View {
        #if os(macOS)
            self
                .padding(12)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        #else
            self
        #endif
    }
}

public struct TCGCollectionRowContent<Artwork: View, Details: View>: View {
    private let layout: (alignment: VerticalAlignment, spacing: CGFloat?)
    private let artwork: Artwork
    private let details: Details

    public init(@ViewBuilder artwork: () -> Artwork, @ViewBuilder details: () -> Details) {
        self.init(layout: (alignment: .top, spacing: nil), artwork: artwork, details: details)
    }

    public init(
        layout: (alignment: VerticalAlignment, spacing: CGFloat?),
        @ViewBuilder artwork: () -> Artwork,
        @ViewBuilder details: () -> Details
    ) {
        self.layout = layout
        self.artwork = artwork()
        self.details = details()
    }

    public var body: some View {
        HStack(alignment: layout.alignment, spacing: layout.spacing) {
            artwork
            details
        }
        .padding(.vertical, 4)
    }
}
