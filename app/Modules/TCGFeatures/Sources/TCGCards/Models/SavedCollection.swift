import Foundation
import TCGClient

/// The read-only collection assembled from data already on this device.
public struct SavedCollection: Sendable {
    public let cards: [CardWithPrice]
    public let summaries: [CardCollectionSummary]
    public let layouts: [CardBinderCollection]
    private let deletedCards: Set<UUID>
    private let deletedCollections: Set<UUID>

    public init(cards: [CardWithPrice], layouts: [CardBinderCollection]) {
        self.init(cards: cards, summaries: [], layouts: layouts, deletedCards: [], deletedCollections: [])
    }

    init(
        cards: [CardWithPrice],
        summaries: [CardCollectionSummary],
        layouts: [CardBinderCollection],
        deletedCards: Set<UUID>,
        deletedCollections: Set<UUID>
    ) {
        self.deletedCards = deletedCards
        self.deletedCollections = deletedCollections

        let rows = Dictionary(cards.map { ($0.card.id, $0) }) { first, second in
            if first.card.updatedAt != second.card.updatedAt {
                return first.card.updatedAt > second.card.updatedAt ? first : second
            }
            let preferred = first.contentHash == nil && second.contentHash != nil ? second : first
            let price = preferred.price?.price != nil ? preferred.price : second.price ?? first.price
            return CardWithPrice(
                card: preferred.card,
                price: price,
                imageURL: preferred.imageURL ?? first.imageURL ?? second.imageURL,
                contentHash: preferred.contentHash,
                searchIdentifiers: preferred.searchIdentifiers
            )
        }
        self.cards = rows.values
            .filter { !deletedCards.contains($0.card.id) }
            .sorted {
                ($0.card.createdAt, $0.card.id.uuidString) > ($1.card.createdAt, $1.card.id.uuidString)
            }
        let byID = Dictionary(layouts.map { ($0.id, $0) }) { first, second in
            first.revision >= second.revision ? first : second
        }
        self.layouts = byID.values
            .filter { !deletedCollections.contains($0.id) }
            .sorted {
                $0.id.uuidString < $1.id.uuidString
            }
        let titles = Dictionary((summaries + self.layouts.map(\.summary)).map { ($0.id, $0) }) { first, second in
            first.revision >= second.revision ? first : second
        }
        self.summaries = titles.values
            .filter { !deletedCollections.contains($0.id) }
            .sorted {
                let comparison = $0.name.localizedStandardCompare($1.name)
                return comparison == .orderedSame
                    ? $0.id.uuidString < $1.id.uuidString : comparison == .orderedAscending
            }
    }

    public var isEmpty: Bool { cards.isEmpty && summaries.isEmpty }

    public func including(
        cards additionalCards: [CardWithPrice],
        layouts additionalLayouts: [CardBinderCollection]
    ) -> Self {
        Self(
            cards: cards + additionalCards,
            summaries: summaries,
            layouts: layouts + additionalLayouts,
            deletedCards: deletedCards,
            deletedCollections: deletedCollections
        )
    }
}
