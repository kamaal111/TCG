//
//  TCGCardsValidationIssue.swift
//  TCGFeatures
//
//  Created by Kamaal M Farah on 7/20/26.
//

package struct TCGCardsValidationIssue: Equatable, Sendable {
    package let field: TCGCardsValidationField
    package let message: String

    package init(field: TCGCardsValidationField, message: String) {
        self.field = field
        self.message = message
    }
}

package enum TCGCardsValidationField: String, Hashable, Sendable {
    case name
    case setName = "set_name"
    case cardNumber = "card_number"
    case quantities
    case purchases
    case notes
    case tags
    case printing = "priced_card_id"
    case collection = "collection_id"
}
