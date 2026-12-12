import Foundation
import TCGClient
import TCGDomain

package struct CardMutationOperations {
    private let client: any TCGCardsClient

    package init(client: any TCGCardsClient) { self.client = client }

    package func create(_ payload: CreateCardPayload) async -> Result<CardWithPrice, TCGCardsOperationError> {
        await client.create(with: payload).mapError(Self.mapCreateError)
    }

    package func update(id: UUID, payload: UpdateCardPayload) async -> Result<CardWithPrice, TCGCardsOperationError> {
        await client.update(id: id, with: payload).mapError(Self.mapUpdateError)
    }

    package func replaceTags(id: UUID, selections: [CardTagSelection]) async -> Result<
        CardWithPrice, TCGCardsOperationError
    > {
        await client.replaceTags(id: id, selections: selections).mapError(Self.mapUpdateError)
    }

    private static func mapCreateError(_ error: CreateCardErrors) -> TCGCardsOperationError {
        switch error {
        case .badRequest(let issues): .validation(mapIssues(issues))
        case .unauthorized, .unavailable, .unknown: .serverUnavailable
        }
    }

    private static func mapUpdateError(_ error: UpdateCardErrors) -> TCGCardsOperationError {
        switch error {
        case .badRequest(let issues): .validation(mapIssues(issues))
        case .notFound: .notFound
        case .unauthorized, .unavailable, .unknown: .serverUnavailable
        }
    }

    private static func mapIssues(_ issues: [TCGClientValidationIssue]) -> [TCGCardsValidationIssue] {
        issues.compactMap { issue in
            guard let path = issue.path.first else { return nil }
            guard let field = TCGCardsValidationField(rawValue: path) else { return nil }
            return .init(field: field, message: issue.message)
        }
    }
}
