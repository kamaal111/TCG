import Foundation

public struct CreateCardPayload: Codable, Equatable, Sendable {
    public let pricedCardID: UUID?
    public let catalogPrinting: CatalogPrintingReference?
    public let automaticPlacement: Bool?
    public let collectionID: UUID?
    public let notes: String?
    public let purchases: [CardPurchase]
    public let tags: [CardTagSelection]?

    public init(printing: PrintingSelection<UUID>, ownership: UpdateCardPayload, automaticPlacement: Bool?) {
        pricedCardID = printing.pricedCardID
        catalogPrinting = printing.catalogPrinting
        self.automaticPlacement = automaticPlacement
        collectionID = ownership.collectionID
        notes = ownership.notes
        purchases = ownership.purchases
        tags = ownership.tags
    }

    private enum CodingKeys: String, CodingKey {
        case automaticPlacement = "automatic_placement"
        case pricedCardID = "priced_card_id"
        case catalogPrinting = "catalog_printing"
        case collectionID = "collection_id"
        case notes, purchases, tags
    }
}

public struct UpdateCardPayload: Codable, Equatable, Sendable {
    public let collectionID: UUID?
    public let notes: String?
    public let purchases: [CardPurchase]
    public let tags: [CardTagSelection]?

    public init(
        notes: String?,
        purchases: [CardPurchase],
        collectionID: UUID?,
        tags: [CardTagSelection]?
    ) {
        self.collectionID = collectionID
        self.notes = notes
        self.purchases = purchases
        self.tags = tags
    }

    private enum CodingKeys: String, CodingKey {
        case collectionID = "collection_id"
        case notes, purchases, tags
    }
}
