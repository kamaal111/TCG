import Foundation
import KamaalExtensions

public struct CardListFilters: Codable, Hashable, Sendable {
    public static let unfiltered = CardListFilters(
        game: nil,
        setNames: [],
        illustrators: [],
        query: nil,
        rarity: nil,
        sort: nil,
        tagID: nil
    )

    public let game: ClientCardGame?
    public let setNames: Set<String>
    public let illustrators: Set<String>
    public let query: String?
    public let rarity: CardFilterSelection?
    public let sort: CardListSort?
    public let tagID: UUID?

    public init(
        game: ClientCardGame?,
        setNames: Set<String>,
        illustrators: Set<String>,
        query: String?,
        rarity: CardFilterSelection?,
        sort: CardListSort?,
        tagID: UUID?
    ) {
        self.sort = sort
        self.tagID = tagID
        self.rarity = rarity?.labels.isEmpty == false ? rarity : nil
        self.game = game
        self.setNames = setNames
        self.illustrators = illustrators
        let trimmed = query?.trimmingByWhitespacesAndNewLines
        self.query = trimmed == "" ? nil : trimmed
    }

    public var isActive: Bool {
        game != nil || !setNames.isEmpty || !illustrators.isEmpty || query != nil || rarity != nil || tagID != nil
    }

    var setNameParameters: [String]? { setNames.isEmpty ? nil : setNames.sorted() }

    var illustratorParameters: [String]? { CardFilterSelection(labels: illustrators).queryParameters }
}
