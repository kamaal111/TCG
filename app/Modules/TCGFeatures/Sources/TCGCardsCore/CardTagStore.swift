import Foundation
import Observation
import TCGCache
import TCGContracts
import TCGDomain

@MainActor
@Observable
package final class CardTagStore {
    private let client: any CardTagClient
    private let now: () -> Date
    private var accountGeneration = UUID()
    private var accountSession = UUID()
    private var downloadedTags: [CardTag]?
    private var tagPages: [TagPageKey: (page: CardTagsPage, checkedAt: Date)] = [:]
    private var editedTags: [UUID: CardTag] = [:]

    package init(client: any CardTagClient, now: @escaping () -> Date) {
        self.client = client
        self.now = now
    }

    package func useDownloadedTags(_ tags: [CardTag]) {
        invalidateReads()
        downloadedTags = tags.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    package func resetAccount() {
        invalidateReads()
        accountSession = UUID()
        editedTags.removeAll()
    }

    package func invalidateReads() {
        accountGeneration = UUID()
        tagPages.removeAll()
    }

    package func listTags(query: String, cursor: String?, force: Bool) async -> Result<CardTagsPage, ListCardTagsError>
    {
        if let downloadedTags {
            let entries =
                query.isEmpty
                ? downloadedTags
                : downloadedTags.filter {
                    $0.name.localizedStandardContains(query)
                }
            return .success(.init(entries: entries, nextCursor: nil))
        }

        let key = TagPageKey(query: query, cursor: cursor)
        if !force, let cached = tagPages[key], CacheFreshness.isFresh(cached.checkedAt, at: now(), lifetime: 30) {
            return .success(cached.page)
        }

        let generation = accountGeneration
        let result = await client.listTags(query: query.isEmpty ? nil : query, cursor: cursor)
        guard generation == accountGeneration, !Task.isCancelled else { return .failure(.unavailable) }
        if case .success(let page) = result {
            if tagPages.count >= 16, let oldest = tagPages.min(by: { $0.value.checkedAt < $1.value.checkedAt }) {
                tagPages.removeValue(forKey: oldest.key)
            }
            tagPages[key] = (page, now())
        }
        return result
    }

    private struct TagPageKey: Hashable {
        let query: String
        let cursor: String?
    }

    package func currentTag(_ tag: CardTag) -> CardTag {
        editedTags[tag.id] ?? tag
    }

    package func updateTag(id: UUID, with values: NewCardTag) async -> Result<CardTag, UpdateCardTagError> {
        guard downloadedTags == nil else { return .failure(.unavailable) }
        let session = accountSession
        let result = await client.updateTag(id: id, with: values)
        guard session == accountSession else { return .failure(.unauthorized) }
        if case .success(let tag) = result {
            editedTags[id] = tag
        }
        return result
    }
}
