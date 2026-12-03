import Foundation
import TCGClient
import TCGDesignSystem

struct CardCollectionPages {
    private(set) var session: TCGCollectionListSession<CardWithPrice, UUID>

    var cards: [CardWithPrice] { session.rows }
    var pagination: TCGCollectionCursor { session.pagination }
    var nextCursor: String? { pagination.nextCursor }
    var visitedCursors: Set<String> { pagination.visitedCursors }
    var pageCount: Int { pagination.pageCount }

    init(cards: [CardWithPrice], pagination: TCGCollectionCursor) {
        session = TCGCollectionListSession(rows: cards, pagination: pagination, identity: \.card.id)
    }

    init(session: TCGCollectionListSession<CardWithPrice, UUID>) {
        self.session = session
    }

    mutating func append(_ page: CardCollectionPage) -> Bool {
        session.append(page.cards, nextCursor: page.nextCursor)
    }
}
