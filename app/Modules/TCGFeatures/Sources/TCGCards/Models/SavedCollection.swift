import Foundation
import TCGClient

/// The read-only collection assembled from data already on this device.
public struct SavedCollection: Sendable {
    public private(set) var cards: [CardWithPrice]
    public private(set) var summaries: [CardCollectionSummary]
    public private(set) var layouts: [CardBinderCollection]
    private let deletedCards: Set<UUID>
    private let deletedCollections: Set<UUID>

    public init() {
        self.init(cards: [], summaries: [], layouts: [], deletedCards: [], deletedCollections: [])
    }

    init(
        cards: [CardWithPrice],
        summaries: [CardCollectionSummary],
        layouts: [CardBinderCollection],
        deletedCards: Set<UUID>,
        deletedCollections: Set<UUID>
    ) {
        self.cards = cards
        self.summaries = summaries
        self.layouts = layouts
        self.deletedCards = deletedCards
        self.deletedCollections = deletedCollections
    }

    public var isEmpty: Bool { cards.isEmpty && summaries.isEmpty }

    public mutating func include(
        cards additionalCards: [CardWithPrice],
        layouts additionalLayouts: [CardBinderCollection]
    ) {
        let rows = Dictionary((cards + additionalCards).map { ($0.card.id, $0) }) { first, second in
            if first.card.updatedAt != second.card.updatedAt {
                return first.card.updatedAt > second.card.updatedAt ? first : second
            }
            let preferred = first.contentHash == nil && second.contentHash != nil ? second : first
            let price = preferred.price?.price != nil ? preferred.price : second.price ?? first.price
            return CardWithPrice(
                card: preferred.card,
                price: price,
                imageURL: preferred.imageURL ?? first.imageURL ?? second.imageURL,
                contentHash: preferred.contentHash
            )
        }
        cards = rows.values
            .filter { !deletedCards.contains($0.card.id) }
            .sorted {
                ($0.card.createdAt, $0.card.id.uuidString) > ($1.card.createdAt, $1.card.id.uuidString)
            }
        let byID = Dictionary((layouts + additionalLayouts).map { ($0.id, $0) }) { first, second in
            first.revision >= second.revision ? first : second
        }
        layouts = byID.values
            .filter { !deletedCollections.contains($0.id) }
            .sorted {
                $0.id.uuidString < $1.id.uuidString
            }
        let titles = Dictionary((summaries + layouts.map(\.summary)).map { ($0.id, $0) }) { first, second in
            first.revision >= second.revision ? first : second
        }
        summaries = titles.values
            .filter { !deletedCollections.contains($0.id) }
            .sorted {
                let comparison = $0.name.localizedStandardCompare($1.name)
                return comparison == .orderedSame
                    ? $0.id.uuidString < $1.id.uuidString : comparison == .orderedAscending
            }
    }
}
