import Foundation
import KamaalExtensions
import KamaalLogger
import LocalAuthentication
import Observation
import TCGClient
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

    init(
        client: TCGClient,
        defaults: UserDefaults,
        store: OfflineCollectionStore,
        grant: any OfflineCollectionAccess,
        hasFreshAuthToken: (() -> Bool)?,
        logger: KamaalLogger
    ) {
        self.logger = logger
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
        guard hasFreshAuthToken(), let snapshot = try? store.read(.downloaded), snapshot.owner == identity else {
            return ([], [])
        }

        return (snapshot.cards, snapshot.collections)
    }

    func openWithFreshToken() {
        guard hasDownload, let signedInOwner, signedInOwner == owner, hasFreshAuthToken(),
            let snapshot = try? store.read(.downloaded), snapshot.owner == signedInOwner
        else { return }
        opened = snapshot
    }

    func open(reason: String) async {
        openWithFreshToken()
        guard opened == nil else { return }
        guard hasDownload, unlockAttempt == nil else { return }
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
        hasDownload && owner == "\(namespace)|\(account)"
    }

    func startupDownload(for account: String, using context: LAContext) async throws -> OfflineCollectionSnapshot? {
        guard hasStartupDownload(for: account) else { return nil }

        let verifiedOwner = try await grant.unlock(using: context, reason: nil)
        guard !Task.isCancelled, hasStartupDownload(for: account) else { return nil }

        return try unlockedDownload(for: verifiedOwner)
    }

    private func unlockedDownload(for verifiedOwner: String) throws -> OfflineCollectionSnapshot {
        guard let download = try store.read(.downloaded),
            download.grantIdentity == verifiedOwner,
            download.owner == owner
        else { throw Failure.incomplete }

        return download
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
        guard opened != nil, let key = OfflineCollectionStore.imageKey(url) else { return nil }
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
        if let download, pending?.etag == download.etag, pending?.grantIdentity == download.grantIdentity {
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
        guard var current = manifest else { throw Failure.incomplete }
        if let existing = downloaded ?? pending, existing.accountID != current.accountID {
            removeDownload()
            logger.warning(
                "offline.sync.skipped",
                fields: fields + [.init("reason", "account_mismatch", privacy: .public)]
            )
            return false
        }
        if !current.needsPreparation.isEmpty {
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
            let refreshed = try await client.manifest(etag: nil)
            try check(token)
            guard let refreshed, refreshed.accountID == current.accountID else {
                throw OfflineCollectionError.changed
            }
            current = refreshed
        }

        let startingPoint = pending?.etag == current.etag ? pending : downloaded
        var next = try await downloadRecords(client: client, manifest: current, previous: startingPoint, owner: owner)
        try check(token)
        try store.save(next, in: .pending)
        hasPendingDownload = true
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
        previous: OfflineCollectionSnapshot?,
        owner: String
    ) async throws -> OfflineCollectionSnapshot {
        let previousEntries = Set(previous?.entries ?? [])
        let retained = Set(manifest.entries.filter(previousEntries.contains))
        let cardIDs = Set(retained.filter { $0.kind == .card }.map(\.id))
        let collectionIDs = Set(retained.filter { $0.kind == .collection }.map(\.id))
        var cards = previous?.cards.filter { cardIDs.contains($0.card.id) } ?? []
        var collections = previous?.collections.filter { collectionIDs.contains($0.id) } ?? []
        let changes = manifest.entries.filter { !retained.contains($0) }
        for offset in stride(from: 0, to: changes.count, by: 100) {
            try Task.checkCancellation()
            let batch = Array(changes.ranged(from: offset, to: offset + 100))
            let records = try await client.records(batch)
            let expectedCards = Set(batch.filter { $0.kind == .card }.map(\.id))
            let expectedCollections = Set(batch.filter { $0.kind == .collection }.map(\.id))
            guard records.cards.count == expectedCards.count,
                Set(records.cards.map(\.card.id)) == expectedCards,
                records.collections.count == expectedCollections.count,
                Set(records.collections.map(\.id)) == expectedCollections
            else { throw Failure.incomplete }
            cards.append(contentsOf: records.cards)
            collections.append(contentsOf: records.collections)
        }
        guard cards.count + collections.count == manifest.entries.count else { throw Failure.incomplete }
        return OfflineCollectionSnapshot(
            owner: owner,
            accountID: manifest.accountID,
            etag: manifest.etag,
            entries: manifest.entries,
            cards: cards.sorted {
                ($0.card.createdAt, $0.card.id.uuidString) > ($1.card.createdAt, $1.card.id.uuidString)
            },
            collections: collections.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
            unavailableImages: [],
            checkedAt: nil
        )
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
