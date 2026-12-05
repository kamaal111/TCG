public struct CreateCollectionPayload: Sendable {
    public struct Layout: Sendable {
        public let columns: Int
        public let rows: Int
        public let pages: [BinderPage]

        public init(columns: Int, rows: Int, pages: [BinderPage]) {
            self.columns = columns
            self.rows = rows
            self.pages = pages
        }
    }

    public let name: String
    public let kind: CollectionKind
    public let layout: Layout?

    public init(name: String, kind: CollectionKind, layout: Layout?) {
        self.name = name
        self.kind = kind
        self.layout = layout
    }
}
