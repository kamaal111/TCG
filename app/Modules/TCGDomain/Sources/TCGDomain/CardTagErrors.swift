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
