public struct TCGScrollPageID<Scope: Hashable>: Hashable {
    private let scope: Scope
    public let cursor: String

    public init(scope: Scope, cursor: String) {
        self.scope = scope
        self.cursor = cursor
    }
}
