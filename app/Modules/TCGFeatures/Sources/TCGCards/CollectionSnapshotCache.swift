import Foundation
import TCGCache
import TCGClient
import TCGDomain
import TCGListSupport

@MainActor
final class CollectionSnapshotCache {
    struct Scope: Codable, Hashable, Sendable {
        var collectionID: UUID?
        var pageID: UUID?
        var game: ClientCardGame?
        var sets: [String] = []
        var illustrators: [String] = []
        var rarities: [String]?
        var tagID: UUID?
        var languages: [String]?
        var query: String?
        var sort: CardListSort?
        var revision: Int?

        static let allCards = Scope()
        static let currentSearchRevision = 1
    }

    struct Page: Codable, Sendable {
        let scope: Scope
        var cards: [CardWithPrice]
        var checkedAt: Date?
        var list: ListState?
    }

    struct ListState: Codable, Sendable {
        let nextCursor: String?
        let visitedCursors: Set<String>
        let pageCount: Int
        let sets: Set<String>
        let illustrators: Set<String>
        let rarities: Set<String>?
        let requiresPricing: Bool?
    }

    private struct VerifiedCard: Codable, Sendable {
        let row: CardWithPrice
        let checkedAt: Date
    }

    private struct Snapshot: Codable, Sendable {
        var summaries: [CardCollectionSummary] = []
        var selected: CardBinderCollection?
        var layouts: [UUID: CardBinderCollection]?
        var deletedCards: Set<UUID>?
        var deletedCollections: Set<UUID>?
        var pages: [Page] = []
        var summariesCheckedAt: Date?
        var verifiedCards: [UUID: VerifiedCard]?
        var prices: [CollectionPricing.Key: OwnedCardPriceUpdate]?
    }

    private let store: AccountSnapshotStore<Snapshot>
    private var snapshot = Snapshot()
    private var latestPriceKeys: [CollectionPricing.CardCurrency: CollectionPricing.Key] = [:]

    var summaries: [CardCollectionSummary] { snapshot.summaries }
    var selected: CardBinderCollection? { snapshot.selected }

    func summariesAreFresh(at now: Date) -> Bool { CachedListLoad.isFresh(snapshot.summariesCheckedAt, at: now) }

    func saveSummaries(_ summaries: [CardCollectionSummary], checkedAt now: Date) {
        let current = Set(summaries.map(\.id))
        let missing = Set(snapshot.summaries.map(\.id)).subtracting(current)
        snapshot.deletedCollections = (snapshot.deletedCollections ?? []).union(missing).subtracting(current)
        for id in missing { snapshot.layouts?.removeValue(forKey: id) }
        if let selected = snapshot.selected, !current.contains(selected.id) { snapshot.selected = nil }
        snapshot.summaries = summaries
        snapshot.summariesCheckedAt = now
        write()
    }

    func freshPage(for scope: Scope, at now: Date, force: Bool) -> Page? {
        snapshot.pages.first {
            $0.scope == scope && CachedListLoad.restoreWithoutFetching(checkedAt: $0.checkedAt, now: now, force: force)
        }
    }

    func verifiedCard(_ id: UUID, at now: Date) -> CardWithPrice? {
        guard let verified = snapshot.verifiedCards?[id], CachedListLoad.isFresh(verified.checkedAt, at: now) else {
            return nil
        }

        return verified.row
    }

    func verify(_ rows: [CardWithPrice], at now: Date, updating scope: Scope?) {
        let changedAliases = rows.compactMap { row -> String? in
            guard let alias = row.card.englishSearchAlias,
                alias != snapshot.verifiedCards?[row.card.id]?.row.card.englishSearchAlias
            else { return nil }
            return alias
        }
        if !changedAliases.isEmpty {
            for index in snapshot.pages.indices where snapshot.pages[index].scope != scope {
                if let query = snapshot.pages[index].scope.query,
                    changedAliases.contains(where: { $0.localizedStandardContains(query) })
                {
                    snapshot.pages[index].checkedAt = nil
                }
            }
        }
        var verified = (snapshot.verifiedCards ?? [:]).filter { CachedListLoad.isFresh($0.value.checkedAt, at: now) }
        for row in rows {
            verified[row.card.id] = VerifiedCard(row: row, checkedAt: now)
            snapshot.deletedCards?.remove(row.card.id)
        }
        snapshot.verifiedCards = verified
        write()
    }

    func invalidateReads() {
        snapshot.summariesCheckedAt = nil
        snapshot.verifiedCards = nil
        for index in snapshot.pages.indices { snapshot.pages[index].checkedAt = nil }
        write()
    }

    func replaceTag(_ tag: CardTag) {
        for index in snapshot.pages.indices {
            snapshot.pages[index].cards = snapshot.pages[index].cards.map { $0.replacingTag(tag) }
        }
    }

    func price(for key: CollectionPricing.Key, on day: Date) -> OwnedCardPriceUpdate? {
        guard key.day == day else { return nil }

        return snapshot.prices?[key]
    }

    func latestPrice(for key: CollectionPricing.Key) -> OwnedCardPriceUpdate? {
        guard let latest = latestPriceKeys[key.cardCurrency], latest.revision == key.revision, latest.day <= key.day
        else { return nil }

        return snapshot.prices?[latest]
    }

    func savePrices(_ prices: [CollectionPricing.Key: OwnedCardPriceUpdate]) {
        guard !prices.isEmpty else { return }

        if snapshot.prices == nil { snapshot.prices = [:] }
        for (key, value) in prices where snapshot.deletedCards?.contains(key.cardID) != true {
            if let previous = latestPriceKeys[key.cardCurrency] {
                guard key.revision >= previous.revision, key.day >= previous.day else { continue }
                snapshot.prices?.removeValue(forKey: previous)
            }
            snapshot.prices?[key] = value
            latestPriceKeys[key.cardCurrency] = key
        }
        write()
    }

    static var defaultRoot: URL {
        URL.cachesDirectory.appending(path: "OnlineCollection-v1", directoryHint: .isDirectory)
    }

    init(root: URL) {
        store = AccountSnapshotStore(root: root, namespace: TCGClient.authenticationStorageNamespace)
    }

    func useAccount(_ account: String?) {
        guard case .changed(let saved) = store.switchAccount(to: account) else { return }
        snapshot = saved ?? Snapshot()
        latestPriceKeys = Dictionary(
            (snapshot.prices ?? [:]).keys.map { ($0.cardCurrency, $0) },
            uniquingKeysWith: { first, second in
                if first.revision == second.revision { return first.day > second.day ? first : second }
                return first.revision > second.revision ? first : second
            }
        )
        snapshot.prices = snapshot.prices?.filter { latestPriceKeys[$0.key.cardCurrency] == $0.key }
    }

    func rows(for scope: Scope) -> [CardWithPrice]? {
        page(for: scope)?.cards
    }

    func page(for scope: Scope) -> Page? {
        snapshot.pages.first { $0.scope == scope }
    }

    func containsSnapshot(for account: String) -> Bool {
        store.containsSnapshot(for: account)
    }

    func startupRows(for account: String) async -> (cards: [CardWithPrice], collections: [CardBinderCollection])? {
        guard let saved = await savedCollection(for: account), !saved.cards.isEmpty else { return nil }

        return (saved.cards, saved.layouts)
    }

    func savedCollection(for account: String) async -> SavedCollection? {
        guard let saved = await store.read(account: account) else { return nil }

        return SavedCollection(
            cards: saved.pages.flatMap(\.cards) + (saved.verifiedCards?.values.map(\.row) ?? []),
            summaries: saved.summaries,
            layouts: (saved.layouts?.values.map { $0 } ?? []) + (saved.selected.map { [$0] } ?? []),
            deletedCards: saved.deletedCards ?? [],
            deletedCollections: saved.deletedCollections ?? []
        )
    }

    func save(_ cards: [CardWithPrice], for scope: Scope) {
        saveRead(cards, for: scope, checkedAt: nil, list: nil)
    }

    func saveRead(_ cards: [CardWithPrice], for scope: Scope, checkedAt: Date?, list: ListState?) {
        let previous = snapshot.pages.first { $0.scope == scope }
        let page = Page(
            scope: scope,
            cards: cards,
            checkedAt: checkedAt ?? previous?.checkedAt,
            list: list ?? previous?.list
        )
        CachedListLoad.store(page, in: &snapshot.pages, keyedBy: \.scope, keeping: .allCards)
        write()
    }

    func saveCollections(_ summaries: [CardCollectionSummary], selected: CardBinderCollection?) {
        snapshot.summaries = summaries
        snapshot.selected = selected
        if let selected {
            var layouts = snapshot.layouts ?? [:]
            layouts[selected.id] = selected
            snapshot.layouts = layouts
        }
        write()
    }

    func removeCard(_ id: UUID) {
        snapshot.deletedCards = (snapshot.deletedCards ?? []).union([id])
        snapshot.verifiedCards?.removeValue(forKey: id)
        snapshot.prices = snapshot.prices?.filter { $0.key.cardID != id }
        latestPriceKeys = latestPriceKeys.filter { $0.key.cardID != id }
        for index in snapshot.pages.indices {
            snapshot.pages[index].cards.removeAll { $0.card.id == id }
        }
        write()
    }

    func removeCollection(_ id: UUID) {
        snapshot.deletedCollections = (snapshot.deletedCollections ?? []).union([id])
        snapshot.layouts?.removeValue(forKey: id)
        if snapshot.selected?.id == id { snapshot.selected = nil }
        snapshot.summaries.removeAll { $0.id == id }
        snapshot.pages.removeAll { $0.scope.collectionID == id }
        write()
    }

    private func write() {
        store.write(snapshot)
    }
}
