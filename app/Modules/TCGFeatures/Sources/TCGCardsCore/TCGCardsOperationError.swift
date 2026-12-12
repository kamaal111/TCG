//
//  TCGCardsOperationError.swift
//  TCGFeatures
//
//  Created by Kamaal M Farah on 7/20/26.
//

import Foundation

package enum TCGCardsOperationError: LocalizedError, Equatable {
    case validation([TCGCardsValidationIssue])
    case notFound
    case serverUnavailable

    package var errorDescription: String? {
        switch self {
        case .validation: String(localized: "Please correct the highlighted fields.", bundle: .module)
        case .notFound: String(localized: "This card is no longer in your collection.", bundle: .module)
        case .serverUnavailable: String(localized: "The server is unavailable. Please try again.", bundle: .module)
        }
    }
}
