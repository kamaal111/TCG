import Foundation
import KamaalExtensions
import KamaalLogger
import LocalAuthentication
import Observation
import TCGCards
import TCGClient
import TCGImageLoading
import TCGUtils

@MainActor
@Observable
final class OfflineCollection {
    enum Policy: String, CaseIterable {
        case wifi, anyConnection, manual
    }

    private enum Failure: Error {
        case incomplete
    }

    private let store: OfflineCollectionStore
    private let grant: any OfflineCollectionAccess
    private let client: TCGOfflineCollectionClient?
    private let hasFreshAuthToken: () -> Bool
    private let loadBrowsingCache: (String) async -> SavedCollection?
    private let namespace: String
    private let session: URLSession
    private let defaults: UserDefaults
    private let logger: KamaalLogger
    private var owner: String?
    private var signedInOwner: String?
    private var generation = UUID()
    private var operation: Task<Void, Never>?
    private var unlockAttempt: UUID?
    private var lastAutomaticAttempt: Date?

    private(set) var hasDownload = false
    private(set) var hasPendingDownload = false
    var hasLocalDownload: Bool { hasDownload || hasPendingDownload }
    private(set) var lastSync: Date?
    private(set) var missingImages = 0
    private(set) var progress: Double?
    private(set) var failed = false
    private(set) var unlockFailed = false
    private(set) var requiresDeviceSecurity = false
    var isUnlocking: Bool { unlockAttempt != nil }
    private(set) var opened: OfflineCollectionSnapshot?

    var policy: Policy {
        didSet { defaults.set(policy.rawValue, forKey: "offlineCollectionPolicy") }
    }

    convenience init(
        client: TCGClient,
        defaults: UserDefaults,
        store: OfflineCollectionStore,
        grant: any OfflineCollectionAccess,
        hasFreshAuthToken: (() -> Bool)?
    ) {
        self.init(
            client: client,
            defaults: defaults,
            store: store,
            grant: grant,
            hasFreshAuthToken: hasFreshAuthToken,
            logger: TCGLogging.logger(from: OfflineCollection.self)
        )
    }

    convenience init(
        client: TCGClient,
        defaults: UserDefaults,
        store: OfflineCollectionStore,
        grant: any OfflineCollectionAccess,
        hasFreshAuthToken: (() -> Bool)?,
        logger: KamaalLogger
    ) {
        self.init(
            client: client,
            defaults: defaults,
            store: store,
            grant: grant,
            hasFreshAuthToken: hasFreshAuthToken,
            logger: logger,
            loadBrowsingCache: TCGCards.savedCollection
        )
    }

    init(
        client: TCGClient,
        defaults: UserDefaults,
        store: OfflineCollectionStore,
        grant: any OfflineCollectionAccess,
        hasFreshAuthToken: (() -> Bool)?,
        logger: KamaalLogger,
        loadBrowsingCache: @escaping (String) async -> SavedCollection?
    ) {
        self.logger = logger
        self.loadBrowsingCache = loadBrowsingCache
        self.client = client.offlineCollection
        self.hasFreshAuthToken = hasFreshAuthToken ?? { client.hasFreshAuthToken }
        self.defaults = defaults
        self.store = store
        self.grant = grant
        namespace = TCGClient.authenticationStorageNamespace
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        session = URLSession(configuration: configuration)
        policy = defaults.string(forKey: "offlineCollectionPolicy").flatMap(Policy.init(rawValue:)) ?? .wifi
        restore()
    }

    func setAccount(_ account: String?) {
        guard let account else {
            signedInOwner = nil
            return
        }
        let identity = "\(namespace)|\(account)"
        if let existing = owner, existing != identity { remove() }
        owner = identity
        signedInOwner = identity
    }

    func automaticSync(wifi: Bool) {
        guard hasDownload || hasPendingDownload, policy != .manual, policy == .anyConnection || wifi,
            operation == nil, owner != nil
        else { return }
        let now = Date.now
        if let lastAutomaticAttempt, now.timeIntervalSince(lastAutomaticAttempt) < 900 { return }
        lastAutomaticAttempt = now
        sync()
    }

    func sync() {
        guard operation == nil, let owner, let client,
            !defaults.bool(forKey: "offlineCollectionRemovalPending")
        else { return }
        failed = false
        requiresDeviceSecurity = !grant.isAvailable
        guard !requiresDeviceSecurity else { return }
        progress = 0
        let token = generation
        let fields: [LogField] = [.init("attempt_id", UUID().uuidString, privacy: .public)]
        logger.info("offline.sync.started", fields: fields)
        operation = Task {
            defer {
                if token == generation {
                    progress = nil
                    operation = nil
                }
            }
            do {
                let completed = try await synchronizeWithRetry(
                    client: client,
                    owner: owner,
                    token: token,
                    fields: fields
                )
                guard completed else { return }
                if token != generation || Task.isCancelled {
                    logger.info("offline.sync.cancelled", fields: fields)
                } else {
                    logger.info(
                        "offline.sync.completed",
                        fields: fields + [
                            .init("missing_artwork_count", object: missingImages, privacy: .public)
                        ]
                    )
                }
            } catch OfflineCollectionError.unauthorized {
                if token == generation {
                    logger.warning(
                        "offline.sync.failed",
                        fields: fields + [
                            .init("reason", "unauthorized", privacy: .public)
                        ]
                    )
                    remove()
                } else {
                    logger.info("offline.sync.cancelled", fields: fields)
                }
            } catch {
                if token != generation || Task.isCancelled || error is CancellationError {
                    logger.info("offline.sync.cancelled", fields: fields)
                }
                if token == generation {
                    if !Task.isCancelled, !(error is CancellationError) {
                        let reason = (error as? OfflineCollectionError) == .changed ? "changed" : "sync_failed"
                        logger.error(
                            "offline.sync.failed",
                            fields: fields + [
                                .init("reason", reason, privacy: .public)
                            ]
                        )
                    }
                    hasPendingDownload = (try? store.read(.pending)) != nil
                    failed = true
                }
            }
        }
    }

    func cachedCollection(for account: String) -> (cards: [CardWithPrice], collections: [CardBinderCollection]) {
        let identity = "\(namespace)|\(account)"
        guard hasFreshAuthToken(), let snapshot = try? localSnapshot(), snapshot.owner == identity else {
            return ([], [])
        }

        return (snapshot.cards, snapshot.collections)
    }

    func openWithFreshToken() {
        guard hasLocalDownload, let signedInOwner, signedInOwner == owner, hasFreshAuthToken(),
            let snapshot = try? localSnapshot(), snapshot.owner == signedInOwner
        else { return }
        opened = snapshot
    }

    func open(reason: String) async {
        openWithFreshToken()
        guard opened == nil else { return }
        guard hasLocalDownload, unlockAttempt == nil else { return }
        let attempt = UUID()
        unlockAttempt = attempt
        unlockFailed = false
        defer {
            if unlockAttempt == attempt { unlockAttempt = nil }
        }

        do {
            let download = try await unlockDownload(reason: reason, attempt: attempt)
            guard unlockAttempt == attempt, !Task.isCancelled else { return }
            opened = download
        } catch {
            if unlockAttempt == attempt, !Task.isCancelled { unlockFailed = true }
        }
    }

    private func unlockDownload(reason: String, attempt: UUID) async throws -> OfflineCollectionSnapshot {
        let verifiedOwner = try await grant.unlock(using: LAContext(), reason: reason)
        guard unlockAttempt == attempt, !Task.isCancelled else { throw CancellationError() }
        return try unlockedDownload(for: verifiedOwner)
    }

    func hasStartupDownload(for account: String) -> Bool {
        hasLocalDownload && owner == "\(namespace)|\(account)"
    }

    func startupDownload(for account: String, using context: LAContext) async throws -> OfflineCollectionSnapshot? {
        guard hasStartupDownload(for: account) else { return nil }

        let verifiedOwner = try await grant.unlock(using: context, reason: nil)
        guard !Task.isCancelled, hasStartupDownload(for: account) else { return nil }

        return try unlockedDownload(for: verifiedOwner)
    }

    private func unlockedDownload(for verifiedOwner: String) throws -> OfflineCollectionSnapshot {
        guard let download = try localSnapshot(),
            download.grantIdentity == verifiedOwner,
            download.owner == owner
        else { throw Failure.incomplete }

        return download
    }

    private func localSnapshot() throws -> OfflineCollectionSnapshot? {
        let downloaded = try store.read(.downloaded)
        guard let pending = try store.read(.pending) else { return downloaded }
        guard let downloaded, pending.grantIdentity == downloaded.grantIdentity else { return downloaded ?? pending }

        var combined = pending
        let cardIDs = Set(pending.cards.map(\.card.id))
        let collectionIDs = Set(pending.collections.map(\.id))
        combined.cards += downloaded.cards.filter { !cardIDs.contains($0.card.id) }
        combined.collections += downloaded.collections.filter { !collectionIDs.contains($0.id) }
        return combined
    }

    func close() {
        unlockAttempt = nil
        unlockFailed = false
        opened = nil
    }

    func removeDownload() {
        let activeOwner = owner
        let activeSignIn = signedInOwner
        remove()
        owner = activeOwner
        signedInOwner = activeSignIn
    }

    func remove() {
        generation = UUID()
        operation?.cancel()
        operation = nil
        progress = nil
        close()
        requiresDeviceSecurity = false
        owner = nil
        signedInOwner = nil
        hasDownload = false
        hasPendingDownload = false
        lastSync = nil
        missingImages = 0
        lastAutomaticAttempt = nil
        defaults.removeObject(forKey: "offlineCollectionLastCheck")
        defaults.set(true, forKey: "offlineCollectionRemovalPending")
        let grantRemoval = Result { try grant.remove() }
        let fileRemoval = Result { try store.remove() }
        failed = (try? grantRemoval.get()) == nil || (try? fileRemoval.get()) == nil
        if !failed { defaults.removeObject(forKey: "offlineCollectionRemovalPending") }
    }

    func imageFile(for url: URL) -> URL? {
        guard let key = OfflineCollectionStore.imageKey(url), store.hasImage(key) else { return nil }
        return store.imageFile(for: key)
    }

    func invalidateImage(at file: URL) {
        guard opened != nil, store.imageFile(for: file.lastPathComponent) == file else { return }
        try? store.removeImage(file.lastPathComponent)
    }

    private func restore() {
        if defaults.bool(forKey: "offlineCollectionRemovalPending") {
            remove()
            return
        }
        do {
            try restoreDownload()
        } catch {
            failed = true
        }
    }

    private func restoreDownload() throws {
        let download = try store.read(.downloaded)
        let pending = try store.read(.pending)
        guard let knownOwner = download?.owner ?? pending?.owner else { return }
        guard knownOwner.hasPrefix("\(namespace)|") else {
            remove()
            return
        }
        owner = knownOwner
        if let download { updateStatus(download) }
        if let download, pending?.etag == download.etag, pending?.grantIdentity == download.grantIdentity,
            pending?.entries == download.entries
        {
            try store.clearPending()
            try store.removeUnusedImages(keeping: download.imageKeys)
        } else {
            hasPendingDownload = pending != nil
            let keys = (download?.imageKeys ?? []).union(pending?.imageKeys ?? [])
            try store.removeUnusedImages(keeping: keys)
        }
    }

    private func synchronizeWithRetry(
        client: TCGOfflineCollectionClient,
        owner: String,
        token: UUID,
        fields: [LogField]
    ) async throws -> Bool {
        do {
            return try await synchronize(client: client, owner: owner, token: token, fields: fields)
        } catch OfflineCollectionError.changed {
            logger.warning("offline.sync.retrying", fields: fields)
            return try await synchronize(client: client, owner: owner, token: token, fields: fields)
        }
    }

    private func synchronize(
        client: TCGOfflineCollectionClient,
        owner: String,
        token: UUID,
        fields: [LogField]
    ) async throws -> Bool {
        let downloaded = try store.read(.downloaded)
        let pending = try store.read(.pending)
        let shouldPrepare = downloaded?.cards.contains { $0.price?.status == .unavailable } == true
        let etag = pending == nil && !shouldPrepare ? downloaded?.etag : nil
        let manifest = try await client.manifest(etag: etag)
        try check(token)
        logger.info(
            "offline.sync.manifest_checked",
            fields: fields + [.init("changed", object: manifest != nil, privacy: .public)]
        )
        if manifest == nil, let downloaded {
            try await refreshImages(for: downloaded, token: token)
            logArtworkCheck(fields: fields)
            return true
        }
        guard let current = manifest else { throw Failure.incomplete }
        if let existing = downloaded ?? pending, existing.accountID != current.accountID {
            removeDownload()
            logger.warning(
                "offline.sync.skipped",
                fields: fields + [.init("reason", "account_mismatch", privacy: .public)]
            )
            return false
        }

        let account = String(owner.dropFirst(namespace.count + 1))
        let browsing = await loadBrowsingCache(account)
        try check(token)
        var next = try await downloadRecords(
            client: client,
            manifest: current,
            downloaded: downloaded,
            pending: pending,
            browsing: browsing,
            owner: owner,
            token: token
        )
        if try await client.manifest(etag: current.etag) != nil { throw OfflineCollectionError.changed }
        try check(token)
        try grant.create(owner: next.grantIdentity)
        next.checkedAt = .now
        try store.save(next, in: .downloaded)
        logger.info(
            "offline.sync.records_committed",
            fields: fields + [.init("result_count", object: next.cards.count, privacy: .public)]
        )
        unlockAttempt = nil
        updateStatus(next)
        if opened != nil { opened = next }
        try store.clearPending()
        hasPendingDownload = false
        try store.removeUnusedImages(keeping: next.imageKeys)
        try await refreshImages(for: next, token: token)
        logArtworkCheck(fields: fields)
        for offset in stride(from: 0, to: current.needsPreparation.count, by: 100) {
            let batch = Array(current.needsPreparation.ranged(from: offset, to: offset + 100))
            do {
                _ = try await client.prepare(batch)
            } catch OfflineCollectionError.unauthorized {
                throw OfflineCollectionError.unauthorized
            } catch {
                try check(token)
                logger.warning("offline.sync.preparation_failed", fields: fields)
                break
            }
            try check(token)
        }
        return true
    }

    private func logArtworkCheck(fields: [LogField]) {
        logger.info(
            "offline.sync.artwork_checked",
            fields: fields + [.init("missing_artwork_count", object: missingImages, privacy: .public)]
        )
    }

    private func refreshImages(for download: OfflineCollectionSnapshot, token: UUID) async throws {
        var updated = download
        let missing = store.imagesToDownload(download.imageURLs, excluding: download.unavailableImages)
        if !missing.isEmpty {
            updated.unavailableImages.formUnion(try await downloadImages(missing, token: token))
            try check(token)
            try store.save(updated, in: .downloaded)
            updateStatus(updated)
        }
        lastSync = .now
        defaults.set(lastSync, forKey: "offlineCollectionLastCheck")
    }

    private func downloadRecords(
        client: TCGOfflineCollectionClient,
        manifest: OfflineCollectionManifest,
        downloaded: OfflineCollectionSnapshot?,
        pending: OfflineCollectionSnapshot?,
        browsing: SavedCollection?,
        owner: String,
        token: UUID
    ) async throws -> OfflineCollectionSnapshot {
        var next = OfflineCollectionSnapshot(
            owner: owner,
            accountID: manifest.accountID,
            etag: manifest.etag,
            entries: [],
            cards: [],
            collections: [],
            unavailableImages: [],
            checkedAt: nil
        )
        let completed = [pending, downloaded]
            .compactMap { $0 }
            .filter { $0.owner == owner && $0.accountID == manifest.accountID }
        let stored = completed.map { snapshot in
            (
                entries: Dictionary(grouping: snapshot.entries, by: \.id),
                cards: Dictionary(grouping: snapshot.cards, by: \.card.id),
                layouts: Dictionary(grouping: snapshot.collections, by: \.id)
            )
        }
        let browsingCards = Dictionary(grouping: browsing?.cards ?? [], by: \.card.id)
        let browsingLayouts = Dictionary(grouping: browsing?.layouts ?? [], by: \.id)
        var changes: [OfflineCollectionEntry] = []
        for entry in manifest.entries {
            let matching = stored.first { candidate in
                candidate.entries[entry.id]?.contains { $0.kind == entry.kind && $0.hash == entry.hash } == true
            }
            switch entry.kind {
            case .card:
                let local = browsingCards[entry.id]?.first
                if let card = matching?.cards[entry.id]?.first {
                    next.cards.append(card)
                } else if let hash = entry.contentHash, let local, local.contentHash == hash {
                    next.cards.append(local)
                } else {
                    changes.append(entry)
                    continue
                }
            case .collection:
                let local = browsingLayouts[entry.id]?.first
                if let layout = matching?.layouts[entry.id]?.first {
                    next.collections.append(layout)
                } else if let revision = entry.layoutRevision, let local, local.revision == revision {
                    next.collections.append(local)
                } else {
                    changes.append(entry)
                    continue
                }
            }
            next.entries.append(entry)
        }
        if !next.entries.isEmpty { try saveCheckpoint(next) }
        for offset in stride(from: 0, to: changes.count, by: 100) {
            try check(token)
            let batch = Array(changes.ranged(from: offset, to: offset + 100))
            let records = try await client.records(batch)
            try check(token)
            let expectedCards = Set(batch.filter { $0.kind == .card }.map(\.id))
            let expectedCollections = Set(batch.filter { $0.kind == .collection }.map(\.id))
            guard records.cards.count == expectedCards.count,
                Set(records.cards.map(\.card.id)) == expectedCards,
                records.collections.count == expectedCollections.count,
                Set(records.collections.map(\.id)) == expectedCollections
            else { throw Failure.incomplete }
            next.cards.append(contentsOf: records.cards)
            next.collections.append(contentsOf: records.collections)
            next.entries.append(contentsOf: batch)
            try saveCheckpoint(next)
        }
        guard next.entries.count == manifest.entries.count else { throw Failure.incomplete }
        next.entries = manifest.entries
        next.cards.sort {
            ($0.card.createdAt, $0.card.id.uuidString) > ($1.card.createdAt, $1.card.id.uuidString)
        }
        next.collections.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return next
    }

    private func saveCheckpoint(_ snapshot: OfflineCollectionSnapshot) throws {
        if !hasLocalDownload { try grant.create(owner: snapshot.grantIdentity) }
        try store.save(snapshot, in: .pending)
        hasPendingDownload = true
        if opened != nil { opened = try localSnapshot() }
    }

    private enum ArtworkDownload: Sendable {
        case downloaded(Data)
        case unavailable
        case retry
    }

    private func downloadImages(_ downloads: [String: URL], token: UUID) async throws -> Set<String> {
        let missing = Array(downloads)
        var unavailable: Set<String> = []
        for offset in stride(from: 0, to: missing.count, by: 2) {
            try check(token)
            try await withThrowingTaskGroup(of: (String, ArtworkDownload).self) { group in
                for (key, url) in missing.ranged(from: offset, to: offset + 2) {
                    group.addTask { [session] in
                        do {
                            if let data = await ImageLoader.shared.cachedData(for: url) {
                                return (key, .downloaded(data))
                            }
                            if let data = try await OfflineCollectionStore.fetchImage(url, session: session) {
                                return (key, .downloaded(data))
                            }
                            return (key, .unavailable)
                        } catch {
                            try Task.checkCancellation()
                            return (key, .retry)
                        }
                    }
                }
                for try await (key, result) in group {
                    try check(token)
                    switch result {
                    case .downloaded(let data): try? store.saveImage(data, key: key)
                    case .unavailable: unavailable.insert(key)
                    case .retry: break
                    }
                }
            }
            progress = Double(min(offset + 2, missing.count)) / Double(missing.count)
        }
        return unavailable
    }

    private func check(_ token: UUID) throws {
        try Task.checkCancellation()
        guard token == generation else { throw CancellationError() }
    }

    private func updateStatus(_ download: OfflineCollectionSnapshot) {
        hasDownload = true
        lastSync = [download.checkedAt, defaults.object(forKey: "offlineCollectionLastCheck") as? Date]
            .unpacked()
            .max()
        missingImages = store.missingImageCount(for: download)
    }
}
