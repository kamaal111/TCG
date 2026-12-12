import Foundation
import TCGClient
import TCGListCore

package struct CardCollectionPages {
    package private(set) var session: TCGCollectionListSession<CardWithPrice, UUID>

    package var cards: [CardWithPrice] { session.rows }
    package var pagination: TCGCollectionCursor { session.pagination }
    package var nextCursor: String? { pagination.nextCursor }
    package var visitedCursors: Set<String> { pagination.visitedCursors }
    package var pageCount: Int { pagination.pageCount }

    package init(cards: [CardWithPrice], pagination: TCGCollectionCursor) {
        session = TCGCollectionListSession(rows: cards, pagination: pagination, identity: \.card.id)
    }

    package init(session: TCGCollectionListSession<CardWithPrice, UUID>) {
        self.session = session
    }

    package mutating func append(_ page: CardCollectionPage) -> Bool {
        session.append(page.cards, nextCursor: page.nextCursor)
    }
}
