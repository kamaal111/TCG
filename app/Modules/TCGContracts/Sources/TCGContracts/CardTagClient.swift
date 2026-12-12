import Foundation
import TCGDomain

public protocol CardTagClient: Sendable {
    func listTags(query: String?, cursor: String?) async -> Result<CardTagsPage, ListCardTagsError>

    func updateTag(id: UUID, with values: NewCardTag) async -> Result<CardTag, UpdateCardTagError>
}
