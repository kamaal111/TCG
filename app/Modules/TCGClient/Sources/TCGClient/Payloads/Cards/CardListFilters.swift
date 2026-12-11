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
        tagID: nil,
        languages: []
    )

    public let game: ClientCardGame?
    public let setNames: Set<String>
    public let illustrators: Set<String>
    public let query: String?
    public let rarity: CardFilterSelection?
    public let sort: CardListSort?
    public let tagID: UUID?
    private let selectedLanguages: [String]?

    public var languages: Set<String> { Set(selectedLanguages ?? []) }

    var languageParameter: String? { ClientCardLanguage.queryParameter(languages) }

    public init(
        game: ClientCardGame?,
        setNames: Set<String>,
        illustrators: Set<String>,
        query: String?,
        rarity: CardFilterSelection?,
        sort: CardListSort?,
        tagID: UUID?,
        languages: Set<String>
    ) {
        self.sort = sort
        self.tagID = tagID
        let effective = ClientCardLanguage.effectiveCodes(languages, for: game)
        selectedLanguages = effective.isEmpty ? nil : effective.sorted()
        self.rarity = rarity?.labels.isEmpty == false ? rarity : nil
        self.game = game
        self.setNames = setNames
        self.illustrators = illustrators
        let trimmed = query?.trimmingByWhitespacesAndNewLines
        self.query = trimmed == "" ? nil : trimmed
    }

    public var isActive: Bool {
        game != nil || !setNames.isEmpty || !illustrators.isEmpty || query != nil || rarity != nil || tagID != nil
            || !languages.isEmpty
    }

    var setNameParameters: [String]? { setNames.isEmpty ? nil : setNames.sorted() }

    var illustratorParameters: [String]? { CardFilterSelection(labels: illustrators).queryParameters }
}
