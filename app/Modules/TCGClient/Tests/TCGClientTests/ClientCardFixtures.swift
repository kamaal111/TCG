import Foundation

@testable import TCGClient

enum ClientCardFixtures {
    static func card(id: UUID, setName: String?, createdAt: Date?, updatedAt: Date?) -> Card {
        let original = PreviewTCGCardsClient.sampleCards[0]
        return Card(
            id: id,
            game: original.game,
            name: original.name,
            setName: setName ?? original.setName,
            cardNumber: original.cardNumber,
            notes: original.notes,
            createdAt: createdAt ?? original.createdAt,
            updatedAt: updatedAt ?? original.updatedAt,
            purchases: original.purchases,
            purchasePriceChangePercent: nil,
            displayCurrency: nil,
            collectionID: original.collectionID,
            allocationAdjustments: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            rarity: nil,
            tags: [],
            language: nil
        )
    }
}
