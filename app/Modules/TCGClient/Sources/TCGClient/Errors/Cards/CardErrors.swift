//
//  CardErrors.swift
//  TCGClient
//
//  Created by Kamaal M Farah on 7/21/26.
//

import OpenAPIRuntime

public enum ListCardsErrors: Error, Equatable {
    case unauthorized
    case collectionNotFound
    case unavailable
    case unknown(status: Int, payload: OpenAPIRuntime.UndocumentedPayload?, cause: Error?)

    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.unauthorized, .unauthorized): true
        case (.collectionNotFound, .collectionNotFound), (.unavailable, .unavailable): true
        case (.unknown(let lhsStatus, _, _), .unknown(let rhsStatus, _, _)): lhsStatus == rhsStatus
        default: false
        }
    }
}

public enum CreateCardErrors: Error, Equatable {
    case badRequest(validations: [TCGClientValidationIssue])
    case unauthorized
    case unavailable
    case unknown(status: Int, payload: OpenAPIRuntime.UndocumentedPayload?, cause: Error?)

    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.badRequest(let lhsIssues), .badRequest(let rhsIssues)): lhsIssues == rhsIssues
        case (.unauthorized, .unauthorized): true
        case (.unavailable, .unavailable): true
        case (.unknown(let lhsStatus, _, _), .unknown(let rhsStatus, _, _)): lhsStatus == rhsStatus
        default: false
        }
    }
}

public enum UpdateCardErrors: Error, Equatable {
    case badRequest(validations: [TCGClientValidationIssue])
    case notFound
    case unauthorized
    case unavailable
    case unknown(status: Int, payload: OpenAPIRuntime.UndocumentedPayload?, cause: Error?)

    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.badRequest(let lhsIssues), .badRequest(let rhsIssues)): lhsIssues == rhsIssues
        case (.notFound, .notFound), (.unauthorized, .unauthorized): true
        case (.unavailable, .unavailable): true
        case (.unknown(let lhsStatus, _, _), .unknown(let rhsStatus, _, _)): lhsStatus == rhsStatus
        default: false
        }
    }
}

public enum DeleteCardsErrors: Error, Equatable {
    case badRequest(validations: [TCGClientValidationIssue])
    case unauthorized
    case unknown(status: Int, payload: OpenAPIRuntime.UndocumentedPayload?, cause: Error?)

    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.badRequest(let lhsIssues), .badRequest(let rhsIssues)): lhsIssues == rhsIssues
        case (.unauthorized, .unauthorized): true
        case (.unknown(let lhsStatus, _, _), .unknown(let rhsStatus, _, _)): lhsStatus == rhsStatus
        default: false
        }
    }
}

public enum CardBackupErrors: Error, Equatable {
    case requestFailed
    case invalidResponse(status: Int)
    case unauthorized
    case badRequest(validations: [TCGClientValidationIssue])
    case unknown(status: Int)
}

public enum OwnedCardReadError: Error, Equatable, Sendable {
    case notFound
    case unauthorized
    case badRequest([TCGClientValidationIssue])
    case unavailable
}

public enum ListCardTagsError: Error, Equatable, Sendable {
    case badRequest([TCGClientValidationIssue])
    case unauthorized
    case unavailable
}

public enum UpdateCardTagError: Error, Equatable, Sendable {
    case badRequest([TCGClientValidationIssue])
    case unauthorized
    case notFound
    case unavailable
}
