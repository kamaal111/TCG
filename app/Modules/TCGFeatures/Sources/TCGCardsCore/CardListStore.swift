import Foundation
import KamaalExtensions
import TCGClient
import TCGDomain

package struct CardListStore {
    package let collectionID: UUID?
    package let filters: CardListFilters
    package var serverSearchMatchIDs: Set<UUID> = []
    package var generation: Int
    package var status: Status
    package var nextCursor: String?
    package var visitedCursors: Set<String> = []
    package var pageCount: Int

    package enum Status {
        case idle
        case loading
        case loaded
    }

    package init(generation: Int) {
        self.init(collectionID: nil, filters: .unfiltered, generation: generation, status: .idle, pageCount: 0)
    }

    package init(collectionID: UUID?, filters: CardListFilters, generation: Int, status: Status, pageCount: Int) {
        self.collectionID = collectionID
        self.filters = filters
        self.generation = generation
        self.status = status
        self.pageCount = pageCount
    }

    package func visibleRows(
        _ cards: [CardWithPrice],
        deletedCardIDs: Set<UUID>,
        selectedCollection: CardBinderCollection?
    ) -> [CardWithPrice] {
        cards.filter { entry in
            guard !deletedCardIDs.contains(entry.card.id) else { return false }
            if let tagID = filters.tagID, !entry.card.tags.contains(where: { $0.id == tagID }) {
                return false
            }

            if let selectedCollection {
                let collectionID = selectedCollection.isUnfiled ? nil : selectedCollection.id
                guard entry.card.collectionID == collectionID else { return false }
            }

            if let game = filters.game {
                guard entry.card.game == game else { return false }
            }

            if let query = filters.query?.trimmingByWhitespacesAndNewLines,
                !query.isEmpty,
                !serverSearchMatchIDs.contains(entry.card.id),
                !entry.matchesSearch(query)
            {
                return false
            }

            guard filters.languages.isEmpty || filters.languages.contains(entry.card.language ?? "") else {
                return false
            }

            let matchesSet = filters.setNames.isEmpty || filters.setNames.contains(entry.card.setName)
            let matchesRarity = filters.rarity?.matches(entry.card.rarity ?? entry.price?.price?.rarity) ?? true
            guard matchesSet, matchesRarity else { return false }

            guard !filters.illustrators.isEmpty else { return true }
            guard entry.card.game == .pokemon else { return false }

            return filters.illustrators.contains {
                $0.caseInsensitiveCompare(entry.card.illustrator ?? "") == .orderedSame
            }
        }
    }

}
