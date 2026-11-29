import Foundation
import KamaalExtensions

public struct CardListFilters: Codable, Hashable, Sendable {
    public static let unfiltered = CardListFilters(game: nil, setNames: [], illustrators: [], query: nil, rarity: nil)

    public let game: ClientCardGame?
    public let setNames: Set<String>
    public let illustrators: Set<String>
    public let query: String?
    public let rarity: CardFilterSelection?

    public init(
        game: ClientCardGame?,
        setNames: Set<String>,
        illustrators: Set<String>,
        query: String?,
        rarity: CardFilterSelection?
    ) {
        self.rarity = rarity?.labels.isEmpty == false ? rarity : nil
        self.game = game
        self.setNames = setNames
        self.illustrators = illustrators
        let trimmed = query?.trimmingByWhitespacesAndNewLines
        self.query = trimmed == "" ? nil : trimmed
    }

    public var isActive: Bool {
        game != nil || !setNames.isEmpty || !illustrators.isEmpty || query != nil || rarity != nil
    }

    var setNameParameters: [String]? { setNames.isEmpty ? nil : setNames.sorted() }

    var illustratorParameters: [String]? { illustrators.isEmpty ? nil : illustrators.sorted() }
}
