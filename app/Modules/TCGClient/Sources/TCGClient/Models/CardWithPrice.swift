//
//  CardWithPrice.swift
//  TCGClient
//

import Foundation

public struct CardWithPrice: Codable, Hashable, Sendable {
    public let card: Card
    public let price: OwnedCardPrice?
    public let imageURL: URL?
    public let contentHash: String?

    public init(card: Card, price: OwnedCardPrice?, imageURL: URL?) {
        self.init(card: card, price: price, imageURL: imageURL, contentHash: nil)
    }

    public init(card: Card, price: OwnedCardPrice?, imageURL: URL?, contentHash: String?) {
        self.card = card
        self.contentHash = contentHash
        self.price = price
        self.imageURL = imageURL ?? price?.price?.imageURL
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let cachedPrice = try container.decodeIfPresent(OwnedCardPrice.self, forKey: .price)
        self.init(
            card: try container.decode(Card.self, forKey: .card),
            price: cachedPrice?.status == .pending ? nil : cachedPrice,
            imageURL: try container.decodeIfPresent(URL.self, forKey: .imageURL),
            contentHash: try container.decodeIfPresent(String.self, forKey: .contentHash)
        )
    }

    public func replacingTag(_ tag: CardTag) -> Self {
        let updated = card.replacingTag(tag)
        guard updated != card else { return self }
        return Self(card: updated, price: price, imageURL: imageURL)
    }

    private enum CodingKeys: String, CodingKey {
        case card
        case price
        case contentHash
        case imageURL = "artworkURL"
    }
}
