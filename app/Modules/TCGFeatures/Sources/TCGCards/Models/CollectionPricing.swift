import Foundation
import KamaalExtensions
import TCGCache
import TCGClient

@MainActor
final class CollectionPricing {
    struct CardCurrency: Hashable {
        let cardID: UUID
        let currency: Currency?
    }

    struct Key: Codable, Hashable, Sendable {
        let cardID: UUID
        let revision: Date
        let currency: Currency?
        let day: Date

        var cardCurrency: CardCurrency { .init(cardID: cardID, currency: currency) }
    }

    private struct Batch {
        let keys: [Key]
        var attempt: Task<Void, Never>?
        var subscribers = RequestSubscribers<Void, Void>()
    }

    private let client: TCGCardsClient
    private let snapshot: CollectionSnapshotCache
    private let now: () -> Date
    private let backgroundTime: PriceRefreshBackgroundTime
    private var pending: [Key: UUID] = [:]
    private var batches: [UUID: Batch] = [:]
    private var retryAfter: [Key: Date] = [:]
    private var generation = UUID()
    private var backgroundAssertion: (id: UUID, end: PriceRefreshBackgroundTime.End)?
    private var waitsForForeground = false

    init(
        client: TCGCardsClient,
        snapshot: CollectionSnapshotCache,
        now: @escaping () -> Date,
        backgroundTime: PriceRefreshBackgroundTime
    ) {
        self.client = client
        self.snapshot = snapshot
        self.now = now
        self.backgroundTime = backgroundTime
    }

    func clear() {
        generation = UUID()
        for batch in batches.values {
            batch.attempt?.cancel()
            batch.subscribers.finish(with: nil)
        }
        batches.removeAll()
        pending.removeAll()
        retryAfter.removeAll()
        endBackgroundTime()
    }

    func resumeAfterBackground() {
        guard waitsForForeground else { return }

        waitsForForeground = false
        for id in Array(batches.keys) { startBatch(id) }
    }

    func needsRefresh(_ rows: [CardWithPrice], currency: Currency?, retry: Bool) -> Bool {
        !eligible(keys(for: rows, currency: currency), retry: retry).isEmpty
    }

    func restoringListPrices(
        _ rows: [CardWithPrice],
        currency: Currency?,
        restoringSnapshot: Bool
    ) -> [CardWithPrice] {
        let entries = zip(rows, keys(for: rows, currency: currency))
        return entries.map { row, key in
            guard restoringSnapshot || row.price == nil || row.price?.status == .pending else { return row }
            guard let update = snapshot.latestPrice(for: key) else { return row }

            return CardWithPrice(
                card: row.card,
                price: update.price,
                imageURL: row.imageURL,
                contentHash: row.contentHash,
                searchIdentifiers: row.searchIdentifiers
            )
        }
    }

    func refresh(_ rows: [CardWithPrice], currency: Currency?, retry: Bool) async -> [CardWithPrice] {
        guard !Task.isCancelled else { return rows }

        let keys = keys(for: rows, currency: currency)
        let token = generation
        let needed = eligible(keys, retry: retry)
        let newKeys = needed.filter { pending[$0] == nil }
        for start in stride(from: 0, to: newKeys.count, by: 100) {
            let batchKeys = Array(newKeys.ranged(from: start, to: start + 100))
            let id = UUID()
            batches[id] = Batch(keys: batchKeys)
            for key in batchKeys { pending[key] = id }
            startBatch(id)
        }

        for id in Set(needed.compactMap { pending[$0] }) {
            guard !Task.isCancelled else { return rows }

            var completion = batches[id]?.subscribers.subscribe(context: ()) { [weak self] subscriber in
                Task { @MainActor in
                    _ = self?.batches[id]?.subscribers.cancel(subscriber)
                }
            }
            _ = await completion?.next(isolation: MainActor.shared)
        }

        guard token == generation, !Task.isCancelled else { return rows }

        let entries = zip(rows, keys)
        return entries.map { row, key in
            guard let update = snapshot.price(for: key, on: key.day) else { return row }

            return CardWithPrice(
                card: row.card.applyingPriceUpdate(update),
                price: update.price,
                imageURL: row.imageURL,
                contentHash: row.contentHash,
                searchIdentifiers: row.searchIdentifiers
            )
        }
    }

    private func eligible(_ keys: [Key], retry: Bool) -> [Key] {
        let instant = now()
        let day = Self.day(for: instant)
        retryAfter = retryAfter.filter { $0.value > instant }
        let unique = Set(keys)
        let eligible = unique.filter { key in
            snapshot.price(for: key, on: day) == nil && (retry || retryAfter[key] == nil)
        }
        return Array(eligible)
    }

    private func keys(for rows: [CardWithPrice], currency: Currency?) -> [Key] {
        let day = Self.day(for: now())
        return rows.map { row in
            Key(
                cardID: row.card.id,
                revision: row.card.updatedAt,
                currency: currency ?? row.card.displayCurrency,
                day: day
            )
        }
    }

    private func startBatch(_ id: UUID) {
        guard !waitsForForeground, let keys = batches[id]?.keys else { return }

        if backgroundAssertion == nil {
            let token = UUID()
            if let end = backgroundTime.begin({ [weak self] in self?.expireBackgroundTime(token) }) {
                backgroundAssertion = (token, end)
            }
        }
        batches[id]?.attempt = Task { await fetch(keys, batchID: id) }
    }

    private func expireBackgroundTime(_ token: UUID) {
        guard backgroundAssertion?.id == token else { return }

        waitsForForeground = true
        for id in Array(batches.keys) {
            batches[id]?.attempt?.cancel()
            batches[id]?.attempt = nil
        }
        endBackgroundTime()
    }

    private func endBackgroundTime() {
        let end = backgroundAssertion?.end
        backgroundAssertion = nil
        end?()
    }

    private func fetch(_ keys: [Key], batchID: UUID) async {
        guard !Task.isCancelled else { return }

        let ids = Array(Set(keys.map(\.cardID))).sorted { $0.uuidString < $1.uuidString }
        let result = await client.prices(ids: ids)
        guard !Task.isCancelled, let batch = batches.removeValue(forKey: batchID) else { return }
        defer {
            if batches.isEmpty { endBackgroundTime() }
            batch.subscribers.finish(with: nil)
        }

        let byID = Dictionary(
            ((try? result.get()) ?? []).map { ($0.cardID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let completion = now()
        var updates: [Key: OwnedCardPriceUpdate] = [:]
        for key in keys {
            pending.removeValue(forKey: key)
            if let update = byID[key.cardID], update.updatedAt == key.revision,
                key.currency == nil || update.displayCurrency == key.currency,
                Self.day(for: completion) == key.day,
                Self.isDailyResult(update.price.status)
            {
                updates[key] = update
                retryAfter.removeValue(forKey: key)
            } else {
                retryAfter[key] = completion.addingTimeInterval(60)
            }
        }
        snapshot.savePrices(updates)
    }

    private static func isDailyResult(_ status: OwnedCardPriceStatus) -> Bool {
        switch status {
        case .priced, .noPrice, .noMatch: true
        case .pending, .unavailable: false
        }
    }

    private static func day(for instant: Date) -> Date {
        let day = floor(instant.timeIntervalSince1970 / 86_400)
        return Date(timeIntervalSince1970: day * 86_400)
    }
}
