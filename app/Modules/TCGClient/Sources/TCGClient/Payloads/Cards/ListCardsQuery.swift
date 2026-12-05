import Foundation

public struct ListCardsQuery: Hashable, Sendable {
    public let filters: CardListFilters
    public let cursor: String?
    public let collectionID: UUID?
    public let includesFilterOptions: Bool
    public var game: ClientCardGame? { filters.game }

    public var illustrators: Set<String> { filters.illustrators }

    public var setNames: Set<String> { filters.setNames }

    public var query: String? { filters.query }

    public init(filters: CardListFilters, cursor: String?, collectionID: UUID?, includesFilterOptions: Bool) {
        self.filters = filters
        self.cursor = cursor
        self.collectionID = collectionID
        self.includesFilterOptions = includesFilterOptions
    }
}
