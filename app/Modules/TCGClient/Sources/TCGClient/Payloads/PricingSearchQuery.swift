import Foundation

public enum ClientCardSearchMode: String, Codable, Hashable, Sendable, CaseIterable {
    case card
    case illustrator
    case all
}

public struct PricingSearchQuery: Equatable, Sendable {
    public let game: ClientCardGame?
    public private(set) var query: String
    public private(set) var languages: Set<ClientCardLanguage>
    public let mode: ClientCardSearchMode
    public private(set) var cursor: String?
    public let rarity: CardFilterSelection?

    public init(
        game: ClientCardGame?,
        query: String,
        languages: Set<ClientCardLanguage>,
        mode: ClientCardSearchMode,
        cursor: String?,
        rarity: CardFilterSelection?
    ) {
        self.rarity = rarity?.labels.isEmpty == false ? rarity : nil
        self.game = game
        self.query = query
        self.languages = languages
        self.mode = mode
        self.cursor = cursor
    }

    public func forPage(cursor: String?) -> Self {
        var request = self
        request.query = query.trimmingByWhitespacesAndNewLines
        request.languages = Set(ClientCardLanguage.normalized(languages, for: game))
        request.cursor = cursor
        return request
    }
}
