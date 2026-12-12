import Foundation
import TCGDomain

struct PreviewTCGSetsClient: TCGSetsClient {
    func list(
        game: ClientCardGame,
        query: String?,
        section: CatalogSetListSection,
        options: ListOptions,
        cursor: String?
    ) async -> Result<CatalogSetPage<CatalogSetSummary>, CatalogSetsError> {
        guard section != .inProgress, !options[CatalogSetListOptions.ownedOnly], cursor == nil,
            let set = Self.sample(for: game)
        else {
            return .success(.init(entries: [], nextCursor: nil))
        }
        let selected = options[ClientCardLanguage.selectionKey]
        guard selected.isEmpty || selected.contains(set.summary.language ?? "") else {
            return .success(.init(entries: [], nextCursor: nil))
        }
        let query = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let matches =
            query.isEmpty
            || set.summary.set.name.localizedCaseInsensitiveContains(query)
            || set.summary.id.localizedCaseInsensitiveContains(query)
        return .success(.init(entries: matches ? [set.summary] : [], nextCursor: nil))
    }

    func checklist(
        game: ClientCardGame,
        setID: String,
        query: String?,
        filter: CatalogChecklistFilter,
        sort: CardListSort,
        rarity: CardFilterSelection,
        illustrators: CardFilterSelection,
        cursor: String?
    ) async -> Result<CatalogChecklistPage, CatalogSetsError> {
        guard let set = Self.sample(for: game), set.summary.id == setID else { return .failure(.notFound) }
        let query = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let illustrator = game == .pokemon ? set.printing.illustrator : nil
        let searchableFields =
            [set.card.name, set.card.printedNumber, set.card.number] + [illustrator].compactMap { $0 }
        let matchesSearch = query.isEmpty || searchableFields.contains { $0.localizedCaseInsensitiveContains(query) }
        let matchesIllustrator =
            illustrators.labels.isEmpty
            || illustrator.map { credit in
                illustrators.labels.contains { $0.caseInsensitiveCompare(credit) == .orderedSame }
            } == true
        let matchesFilters = filter != .owned && rarity.matches(set.printing.rarity) && matchesIllustrator
        let cards = cursor == nil && matchesSearch && matchesFilters ? [set.card] : []
        return .success(
            .init(
                availableRarities: Set([set.printing.rarity].compactMap { $0 }),
                availableIllustrators: game == .pokemon ? Set([illustrator].compactMap { $0 }) : nil,
                cards: .init(entries: cards, nextCursor: nil),
                set: set.summary
            )
        )
    }

    func detail(
        game: ClientCardGame,
        setID: String,
        number: String,
        printingKey: String?
    ) async -> Result<[PricedCard], CatalogSetsError> {
        guard let set = Self.sample(for: game), set.summary.id == setID, set.card.number == number else {
            return .failure(.notFound)
        }
        return .success([set.printing])
    }

    private static func sample(for game: ClientCardGame) -> (
        summary: CatalogSetSummary, card: CatalogSetCard, printing: PricedCard
    )? {
        guard let printing = PreviewTCGPricingClient.samplePricedCards.first(where: { $0.game == game }),
            let name = printing.setName
        else { return nil }
        let id = game == .pokemon ? "swsh12pt5" : "op09"
        let summary = CatalogSetSummary(
            set: .init(id: id, name: name),
            logo: nil,
            symbol: nil,
            language: "en",
            releaseDate: nil,
            progress: .init(collected: 0, total: 1)
        )
        let card = CatalogSetCard(
            number: printing.cardNumber,
            printedNumber: printing.cardNumber,
            name: printing.name,
            imageURL: printing.imageURL,
            owned: false,
            printing: nil
        )
        return (summary, card, printing)
    }
}
