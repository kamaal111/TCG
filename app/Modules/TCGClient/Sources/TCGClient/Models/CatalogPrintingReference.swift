public struct CatalogPrintingReference: Codable, Hashable, Sendable {
    public let game: ClientCardGame
    public let pricingID: String
    public let setID: String

    public init(game: ClientCardGame, pricingID: String, setID: String) {
        self.game = game
        self.pricingID = pricingID
        self.setID = setID
    }

    static func fromGenerated(_ reference: Components.Schemas.CatalogPrintingReference) -> Self {
        let game: ClientCardGame =
            switch reference.game {
            case .onePiece: .onePiece
            case .pokemon: .pokemon
            }
        return .init(game: game, pricingID: reference.pricingId, setID: reference.setId)
    }

    var generated: Components.Schemas.CatalogPrintingReference {
        let game: Components.Schemas.CatalogPrintingReference.GamePayload =
            switch self.game {
            case .onePiece: .onePiece
            case .pokemon: .pokemon
            }
        return .init(game: game, pricingId: pricingID, setId: setID)
    }

    private enum CodingKeys: String, CodingKey {
        case game
        case pricingID = "pricing_id"
        case setID = "set_id"
    }
}

public enum PrintingSelection<PriceID: Sendable>: Sendable {
    case pricedCard(PriceID)
    case catalog(CatalogPrintingReference)

    var pricedCardID: PriceID? {
        switch self {
        case .pricedCard(let id): id
        case .catalog: nil
        }
    }

    var catalogPrinting: CatalogPrintingReference? {
        switch self {
        case .pricedCard: nil
        case .catalog(let reference): reference
        }
    }
}
