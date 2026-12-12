//
//  TCGSearchOperationError.swift
//  TCGFeatures
//

import Foundation

package enum TCGSearchOperationError: LocalizedError, Equatable {
    case invalidQuery
    case serverUnavailable

    package var errorDescription: String {
        switch self {
        case .invalidQuery: String(localized: "Enter at least two characters to search.", bundle: .module)
        case .serverUnavailable: String(localized: "The server is unavailable. Please try again.", bundle: .module)
        }
    }
}
