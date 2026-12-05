public struct SaveWishlistPrinting: Codable, Equatable, Sendable {
    public let pricedCardID: String?
    public let catalogPrinting: CatalogPrintingReference?

    public init(printing: PrintingSelection<String>) {
        pricedCardID = printing.pricedCardID
        catalogPrinting = printing.catalogPrinting
    }

    private enum CodingKeys: String, CodingKey {
        case pricedCardID = "priced_card_id"
        case catalogPrinting = "catalog_printing"
    }
}
