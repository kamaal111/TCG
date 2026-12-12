//
//  Card.swift
//  TCGClient
//
//  Created by Kamaal M Farah on 7/20/26.
//

import Foundation
import KamaalExtensions
import TCGDomain

public enum ClientCardGame: String, Codable, Hashable, Sendable, CaseIterable {
    case onePiece = "one_piece"
    case pokemon

    public var title: String {
        switch self {
        case .onePiece: String(localized: "One Piece")
        case .pokemon: String(localized: "Pokémon")
        }
    }
}

public enum CardCondition: String, Codable, Hashable, Sendable, CaseIterable {
    case mint
    case nearMint = "near_mint"
    case excellent
    case good
    case played
    case damaged

    public var title: String {
        switch self {
        case .mint: String(localized: "Mint")
        case .nearMint: String(localized: "Near mint")
        case .excellent: String(localized: "Excellent")
        case .good: String(localized: "Good")
        case .played: String(localized: "Played")
        case .damaged: String(localized: "Damaged")
        }
    }
}

public struct CardConditionQuantity: Codable, Hashable, Sendable {
    public let condition: CardCondition
    public let quantity: Int

    public init(condition: CardCondition, quantity: Int) {
        self.condition = condition
        self.quantity = quantity
    }

    public static func totals(_ quantities: [Self]) -> [CardCondition: Int] {
        quantities.reduce(into: [:]) { totals, quantity in
            totals[quantity.condition, default: 0] += quantity.quantity
        }
    }
}

public struct Card: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let collectionID: UUID?
    public let allocationAdjustments: Int?
    public let game: ClientCardGame
    public let name: String
    public let setName: String
    public let cardNumber: String
    public let illustrator: String?
    public let language: String?
    public let rarity: String?
    public let englishSearchAlias: String?
    public let notes: String?
    public let purchases: [CardPurchase]
    private var assignedTags: [CardTag]?
    public var tags: [CardTag] { assignedTags ?? [] }
    public let purchasePriceChangePercent: Double?
    public let displayCurrency: Currency?
    public let createdAt: Date
    public let updatedAt: Date

    /// Also recognizes marked card numbers and game-specific number shorthand in downloaded collections.
    public func matchesSearch(_ query: String) -> Bool {
        let number = CardNumberSearch(game: game, query: query)
        if let number, number.kind != .shorthand {
            return number.matches(cardNumber)
                && (number.qualifier.isEmpty
                    || name.localizedStandardContains(number.qualifier)
                    || englishSearchAlias?.localizedStandardContains(number.qualifier) == true)
        }

        return name.localizedStandardContains(query)
            || englishSearchAlias?.localizedStandardContains(query) == true
            || setName.localizedStandardContains(query)
            || cardNumber.localizedStandardContains(query)
            || illustrator?.localizedStandardContains(query) == true
            || (number?.qualifier.isEmpty == true && number?.matches(cardNumber) == true)
    }

    public init(
        id: UUID,
        game: ClientCardGame,
        name: String,
        setName: String,
        cardNumber: String,
        notes: String?,
        createdAt: Date,
        updatedAt: Date,
        purchases: [CardPurchase],
        purchasePriceChangePercent: Double?,
        displayCurrency: Currency?,
        collectionID: UUID?,
        allocationAdjustments: Int?,
        illustrator: String?,
        englishSearchAlias: String?,
        rarity: String?,
        tags: [CardTag],
        language: String?
    ) {
        self.collectionID = collectionID
        self.allocationAdjustments = allocationAdjustments
        self.id = id
        self.game = game
        self.name = name
        self.setName = setName
        self.language = language
        self.illustrator = illustrator
        self.rarity = rarity
        self.englishSearchAlias = englishSearchAlias
        self.cardNumber = cardNumber
        self.notes = notes
        self.purchases = purchases
        assignedTags = tags.isEmpty ? nil : tags
        self.purchasePriceChangePercent = purchasePriceChangePercent
        self.displayCurrency = displayCurrency
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var totalQuantity: Int { purchases.sum(by: \.quantity) }

    func replacingTags(_ tags: [CardTag]) -> Self {
        var card = self
        card.assignedTags = tags.isEmpty ? nil : tags
        return card
    }

    func replacingTag(_ tag: CardTag) -> Self {
        guard let index = tags.firstIndex(where: { $0.id == tag.id }), tags[index] != tag else { return self }
        var tags = self.tags
        tags[index] = tag
        return replacingTags(tags)
    }

    public var quantities: [CardConditionQuantity] {
        let totals = CardConditionQuantity.totals(
            purchases.map { CardConditionQuantity(condition: $0.condition, quantity: $0.quantity) }
        )
        return CardCondition.allCases.compactMap { condition in
            guard let quantity = totals[condition] else { return nil }
            return CardConditionQuantity(condition: condition, quantity: quantity)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case language
        case collectionID = "collection_id"
        case allocationAdjustments = "allocation_adjustments"
        case id
        case game
        case name
        case notes
        case purchases
        case assignedTags = "tags"
        case purchasePriceChangePercent = "purchase_price_change_percent"
        case displayCurrency = "display_currency"
        case setName = "set_name"
        case illustrator
        case rarity
        case englishSearchAlias = "english_search_alias"
        case cardNumber = "card_number"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

extension Card {
    /// Applies display values and purchase backfills without replacing owned-card details.
    public func replacingDisplay(with source: Card?) -> Card {
        replacingDisplay(
            purchases: source?.purchases ?? [],
            currency: source?.displayCurrency,
            illustrator: source?.illustrator,
            purchasePriceChangePercent: source?.purchasePriceChangePercent
        )
    }

    public func applyingPriceUpdate(_ update: OwnedCardPriceUpdate) -> Card {
        replacingDisplay(
            purchases: update.purchases,
            currency: update.displayCurrency,
            illustrator: update.illustrator,
            purchasePriceChangePercent: update.purchasePriceChangePercent
        )
    }

    private func replacingDisplay(
        purchases displayPurchases: [CardPurchase],
        currency: Currency?,
        illustrator: String?,
        purchasePriceChangePercent: Double?
    ) -> Card {
        let batches = Dictionary(
            displayPurchases.compactMap { batch in batch.id.map { ($0, batch) } },
            uniquingKeysWith: { first, _ in first }
        )
        return Card(
            id: id,
            game: game,
            name: name,
            setName: setName,
            cardNumber: cardNumber,
            notes: notes,
            createdAt: createdAt,
            updatedAt: updatedAt,
            purchases: purchases.map { purchase in
                let updated = purchase.id.flatMap { batches[$0] }
                let backfill = purchase.purchasePrice == nil ? updated : nil
                return CardPurchase(
                    id: purchase.id,
                    condition: purchase.condition,
                    quantity: purchase.quantity,
                    purchasePrice: purchase.purchasePrice ?? backfill?.purchasePrice,
                    currency: purchase.currency ?? backfill?.currency,
                    automaticPriceDate: purchase.automaticPriceDate ?? backfill?.automaticPriceDate,
                    displayPrice: updated?.displayPrice
                )
            },
            purchasePriceChangePercent: purchasePriceChangePercent,
            displayCurrency: currency,
            collectionID: collectionID,
            allocationAdjustments: allocationAdjustments,
            illustrator: illustrator ?? self.illustrator,
            englishSearchAlias: englishSearchAlias,
            rarity: rarity,
            tags: tags,
            language: language
        )
    }
}
