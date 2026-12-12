import Foundation
import HTTPTypes
import KamaalAuth
import KamaalLogger
import LocalAuthentication
import OpenAPIRuntime
import TCGCards
import TCGOfflineStorage
import TCGUtils
import Testing

@testable import TCGApp
@testable import TCGClient

@MainActor
struct OfflineCollectionTests {
    @Test func `A fresh token opens the matching signed-in account without device authentication`() throws {
        let fixture = try makeFixture(hasFreshAuthToken: true)
        defer { try? fixture.store.remove() }
        fixture.download.setAccount("owner@example.com")

        fixture.download.openWithFreshToken()

        #expect(fixture.download.opened?.accountID == "owner-id")
        #expect(!fixture.download.isUnlocking)
    }

    @Test func `A fresh token without a matching signed-in account cannot bypass device authentication`() throws {
        let fixture = try makeFixture(hasFreshAuthToken: true)
        defer { try? fixture.store.remove() }

        fixture.download.openWithFreshToken()

        #expect(fixture.download.opened == nil)
    }

    @Test func `A token due for refresh leaves the collection locked until device authentication`() throws {
        let fixture = try makeFixture(hasFreshAuthToken: false)
        defer { try? fixture.store.remove() }
        fixture.download.setAccount("owner@example.com")

        fixture.download.openWithFreshToken()

        #expect(fixture.download.opened == nil)
        #expect(!fixture.download.isUnlocking)
    }

    @Test func `A restored download opens after device authentication`() async throws {
        let fixture = try makeFixture(hasFreshAuthToken: false)
        defer { try? fixture.store.remove() }
        let attempt = Task { await fixture.download.open(reason: "Unlock") }
        let unlock = try #require(await fixture.grant.nextUnlock())
        unlock.resume(returning: fixture.identity)
        await attempt.value

        #expect(fixture.download.opened?.accountID == "owner-id")
        #expect(!fixture.download.isUnlocking)
    }

    @Test func `Startup fallback requires the matching download and its device grant`() async throws {
        let fixture = try makeFixture(hasFreshAuthToken: true)
        defer { try? fixture.store.remove() }
        #expect(!fixture.download.hasStartupDownload(for: "other@example.com"))
        #expect(try await fixture.download.startupDownload(for: "other@example.com", using: LAContext()) == nil)

        let attempt = Task {
            try await fixture.download.startupDownload(for: "owner@example.com", using: LAContext())
        }
        let unlock = try #require(await fixture.grant.nextUnlock())
        unlock.resume(returning: fixture.identity)

        #expect(try await attempt.value?.accountID == "owner-id")
        #expect(fixture.download.opened == nil)
    }

    @Test func `Closing during authentication discards a late unlock`() async throws {
        let fixture = try makeFixture(hasFreshAuthToken: false)
        defer { try? fixture.store.remove() }
        let attempt = Task { await fixture.download.open(reason: "Unlock") }
        let unlock = try #require(await fixture.grant.nextUnlock())
        fixture.download.close()
        unlock.resume(returning: fixture.identity)
        await attempt.value

        #expect(fixture.download.opened == nil)
        #expect(!fixture.download.isUnlocking)
        #expect(fixture.download.hasDownload)
    }

    @Test func `Switching accounts invalidates a pending unlock and removes the old download`() async throws {
        let fixture = try makeFixture(hasFreshAuthToken: false)
        defer { try? fixture.store.remove() }
        let attempt = Task { await fixture.download.open(reason: "Unlock") }
        let unlock = try #require(await fixture.grant.nextUnlock())
        fixture.download.setAccount("another@example.com")
        unlock.resume(returning: fixture.identity)
        await attempt.value

        #expect(fixture.download.opened == nil)
        #expect(!fixture.download.hasDownload)
        #expect(try fixture.store.read(.downloaded) == nil)
        #expect(fixture.grant.removed)
    }

    @Test func `Removing the download on sign-out closes the unlocked copy`() async throws {
        let fixture = try makeFixture(hasFreshAuthToken: false)
        defer { try? fixture.store.remove() }
        let attempt = Task { await fixture.download.open(reason: "Unlock") }
        let unlock = try #require(await fixture.grant.nextUnlock())
        unlock.resume(returning: fixture.identity)
        await attempt.value

        fixture.download.remove()

        #expect(fixture.download.opened == nil)
        #expect(!fixture.download.hasDownload)
        #expect(try fixture.store.read(.downloaded) == nil)
        #expect(fixture.grant.removed)
    }

    @Test func `A retried offline sync records committed stages under one attempt`() async throws {
        let holder = LogHolder(max: 8)
        let transport = RetryingManifestTransport()
        let fixture = try makeSyncFixture(transport: transport, holder: holder)
        defer { try? fixture.store.remove() }

        fixture.download.sync()

        await waitForSync(fixture.download)
        let logs = await holder.logs
        #expect(
            logs.map(\.message) == [
                "offline.sync.started",
                "offline.sync.manifest_checked",
                "offline.sync.retrying",
                "offline.sync.manifest_checked",
                "offline.sync.records_committed",
                "offline.sync.artwork_checked",
                "offline.sync.completed",
            ]
        )
        let attempt = try #require(logs.first?.fields().first { $0.name == "attempt_id" })
        #expect(logs.allSatisfy { $0.fields().contains(attempt) })
        #expect(logs.last?.fields().first { $0.name == "missing_artwork_count" }?.value.displayText == "0")
        #expect(await transport.requestCount == 4)
        #expect(!fixture.download.hasPendingDownload)
        #expect(!fixture.download.failed)
    }

    @Test func `Downloads 101 changed records in ordered requests of 100 and 1`() async throws {
        let ids = (1...101).map { String(format: "00000000-0000-4000-8000-%012d", $0) }
        let transport = RecordBatchTransport(ids: ids, interruptSecondBatch: false, cards: false, catalogSearch: false)
        let holder = LogHolder(max: 8)
        let fixture = try makeSyncFixture(transport: transport, holder: holder)
        defer { try? fixture.store.remove() }

        fixture.download.sync()
        await waitForSync(fixture.download)

        #expect(await transport.batches == [Array(ids.prefix(100)), Array(ids.suffix(1))])
        let downloaded = try fixture.store.read(.downloaded)
        let saved = try #require(downloaded)
        #expect(saved.entries.map { $0.id.uuidString.lowercased() } == ids)
        #expect(saved.collections.count == 101)
        #expect(await holder.logs.last?.message == "offline.sync.completed")
    }

    @Test func `An interrupted first download opens after restart and resumes from its last batch`() async throws {
        let ids = (1...106).map { String(format: "00000000-0000-4000-8000-%012d", $0) }
        let transport = RecordBatchTransport(ids: ids, interruptSecondBatch: true, cards: true, catalogSearch: false)
        let fixture = try makeSyncFixture(transport: transport, holder: LogHolder(max: nil))
        defer { try? fixture.store.remove() }
        fixture.download.setAccount("owner@example.com")
        fixture.download.removeDownload()

        fixture.download.sync()
        await waitForSync(fixture.download)

        #expect(fixture.download.failed)
        #expect(!fixture.download.hasDownload)
        let checkpoint = try fixture.store.read(.pending)
        try #require(checkpoint?.cards.count == 100)
        let restored = OfflineCollection(
            client: .default(),
            defaults: try #require(UserDefaults(suiteName: UUID().uuidString)),
            store: fixture.store,
            grant: fixture.grant,
            hasFreshAuthToken: { false },
            logger: TCGLogging.logger(from: OfflineCollection.self),
            loadBrowsingCache: TCGCards.savedCollection
        )
        let attempt = Task { await restored.open(reason: "Unlock") }
        let unlock = try #require(await fixture.grant.nextUnlock())
        unlock.resume(returning: fixture.identity)
        await attempt.value
        #expect(restored.opened?.cards.count == 100)

        fixture.download.sync()
        await waitForSync(fixture.download)
        #expect(await transport.batches.map(\.count) == [100, 6, 6])
        let savedDownload = try fixture.store.read(.downloaded)
        let completed = try #require(savedDownload)
        #expect(completed.cards.count == 106)
        #expect(try fixture.store.read(.pending) == nil)

        let interrupted = try #require(restored.opened)
        let downloadedIDs = Set(interrupted.cards.map(\.card.id))
        let fromBrowsing = completed.cards.filter { !downloadedIDs.contains($0.card.id) }.prefix(4)
        let cached = SavedCollection(cards: Array(fromBrowsing) + interrupted.cards.prefix(1), layouts: [])
        let saved = cached.including(cards: interrupted.cards, layouts: interrupted.collections)
        #expect(cached.cards.count == 5)
        #expect(saved.cards.count == 104)
    }

    @Test func `Sync reuses a complete browsing record with the manifest fingerprint`() async throws {
        let card = try #require(PreviewTCGCardsClient.sampleCards.first)
        let hash = String(repeating: "a", count: 64)
        let transport = RecordBatchTransport(
            ids: [card.id.uuidString.lowercased()],
            interruptSecondBatch: false,
            cards: true,
            catalogSearch: false
        )
        let saved = SavedCollection(
            cards: [.init(card: card, price: nil, imageURL: nil, contentHash: hash, searchIdentifiers: nil)],
            layouts: []
        )
        let fixture = try makeSyncFixture(transport: transport, holder: LogHolder(max: nil), cache: saved)
        defer { try? fixture.store.remove() }

        fixture.download.sync()
        await waitForSync(fixture.download)

        #expect(await transport.batches.isEmpty)
        #expect(try fixture.store.read(.downloaded)?.cards == saved.cards)
    }

    @Test func `Sync fetches enriched records instead of reusing browsing cards without search metadata`() async throws
    {
        let card = try #require(PreviewTCGCardsClient.sampleCards.first)
        let id = card.id.uuidString.lowercased()
        let transport = RecordBatchTransport(ids: [id], interruptSecondBatch: false, cards: true, catalogSearch: true)
        let saved = SavedCollection(
            cards: [
                .init(
                    card: card,
                    price: nil,
                    imageURL: nil,
                    contentHash: String(repeating: "a", count: 64),
                    searchIdentifiers: nil
                )
            ],
            layouts: []
        )
        let fixture = try makeSyncFixture(transport: transport, holder: LogHolder(max: nil), cache: saved)
        defer { try? fixture.store.remove() }

        fixture.download.sync()
        await waitForSync(fixture.download)

        #expect(await transport.batches == [[id]])
        let downloaded = try #require(fixture.store.read(.downloaded)?.cards.first)
        #expect(downloaded.matchesSearch("sv5m_ja #072/071"))
    }

    private func waitForSync(_ download: OfflineCollection) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(15))
        while download.progress != nil, clock.now < deadline {
            try? await clock.sleep(for: .milliseconds(10))
        }
        #expect(download.progress == nil)
    }

    private func makeSyncFixture(transport: any ClientTransport, holder: LogHolder) throws -> (
        download: OfflineCollection, store: OfflineCollectionStore, grant: ControlledOfflineAccess, identity: String
    ) {
        try makeSyncFixture(transport: transport, holder: holder, cache: nil)
    }

    private func makeSyncFixture(transport: any ClientTransport, holder: LogHolder, cache: SavedCollection?) throws -> (
        download: OfflineCollection, store: OfflineCollectionStore, grant: ControlledOfflineAccess, identity: String
    ) {
        let credentials = Credentials(
            authToken: "auth-token",
            authTokenExpiryDate: .distantFuture,
            sessionToken: "session-token",
            sessionUpdateAge: 1800,
            lastSessionUpdate: .now
        )
        let credentialsKey = "offline-sync-tests"
        let client = TCGClient.default(
            transport: transport,
            credentialsKeychainKey: credentialsKey,
            credentialsStore: InMemoryCredentialsStore(seed: try JSONEncoder().encode(credentials), key: credentialsKey)
        )
        return try makeFixture(
            hasFreshAuthToken: true,
            client: client,
            logger: KamaalLogger(from: OfflineCollection.self, holder: holder),
            cache: cache
        )
    }

    private func makeFixture(hasFreshAuthToken: Bool) throws -> (
        download: OfflineCollection, store: OfflineCollectionStore, grant: ControlledOfflineAccess, identity: String
    ) {
        try makeFixture(
            hasFreshAuthToken: hasFreshAuthToken,
            client: .default(),
            logger: KamaalLogger(from: OfflineCollection.self),
            cache: nil
        )
    }

    private func makeFixture(hasFreshAuthToken: Bool, client: TCGClient, logger: KamaalLogger, cache: SavedCollection?)
        throws -> (
            download: OfflineCollection, store: OfflineCollectionStore, grant: ControlledOfflineAccess, identity: String
        )
    {
        let identifier = UUID().uuidString
        let store = OfflineCollectionStore(root: FileManager.default.temporaryDirectory.appending(path: identifier))
        let defaults = try #require(UserDefaults(suiteName: identifier))
        let snapshot = OfflineCollectionSnapshot(
            owner: "\(TCGClient.authenticationStorageNamespace)|owner@example.com",
            accountID: "owner-id",
            etag: "current",
            entries: [],
            cards: [],
            collections: [],
            unavailableImages: [],
            checkedAt: nil
        )
        try store.save(snapshot, in: .downloaded)
        let grant = ControlledOfflineAccess()
        let download = OfflineCollection(
            client: client,
            defaults: defaults,
            store: store,
            grant: grant,
            hasFreshAuthToken: { hasFreshAuthToken },
            logger: logger,
            loadBrowsingCache: { _ in cache }
        )
        return (download, store, grant, snapshot.grantIdentity)
    }
}

@MainActor
private final class ControlledOfflineAccess: OfflineCollectionAccess {
    private let stream = AsyncStream<CheckedContinuation<String, any Error>>.makeStream()
    private(set) var removed = false
    let isAvailable = true

    func create(owner: String) throws {}

    func unlock(using context: LAContext, reason: String?) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            stream.continuation.yield(continuation)
        }
    }

    func remove() throws { removed = true }

    func nextUnlock() async -> CheckedContinuation<String, any Error>? {
        var iterator = stream.stream.makeAsyncIterator()
        return await iterator.next()
    }
}

private actor RetryingManifestTransport: ClientTransport {
    private(set) var requestCount = 0

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (
        HTTPResponse, HTTPBody?
    ) {
        requestCount += 1
        let etag = "\"current\""
        guard requestCount <= 3 else {
            return (HTTPResponse(status: .notModified, headerFields: [.eTag: etag]), nil)
        }
        let response = HTTPResponse(status: .ok, headerFields: [.contentType: "application/json", .eTag: etag])
        let manifest = """
            {"version":1,"account_id":"owner-id","entries":[],"needs_preparation":[]}
            """
        return (response, HTTPBody(manifest))
    }
}

private actor RecordBatchTransport: ClientTransport {
    private struct RecordsRequest: Decodable {
        struct Entry: Decodable { let id: String }
        let entries: [Entry]
    }

    private let ids: [String]
    private(set) var batches: [[String]] = []
    private var needsManifest = true
    private let interruptSecondBatch: Bool
    private let cards: Bool
    private let catalogSearch: Bool

    init(ids: [String], interruptSecondBatch: Bool, cards: Bool, catalogSearch: Bool) {
        self.ids = ids
        self.interruptSecondBatch = interruptSecondBatch
        self.cards = cards
        self.catalogSearch = catalogSearch
    }

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (
        HTTPResponse, HTTPBody?
    ) {
        let etag = "\"updated\""
        let headers: HTTPFields = [.contentType: "application/json", .eTag: etag]
        switch request.path {
        case "/app-api/cards/offline/manifest":
            guard needsManifest else { return (HTTPResponse(status: .notModified, headerFields: headers), nil) }
            needsManifest = false
            let kind = cards ? "card" : "collection"
            let hash = String(repeating: "a", count: 64)
            let contentHash = catalogSearch ? "" : #","content_hash":"\#(hash)""#
            let entries =
                ids
                .map { id in
                    """
                    {"kind":"\(kind)","id":"\(id)","hash":"\(hash)"\(contentHash)}
                    """
                }
                .joined(separator: ",")
            let manifest = """
                {"version":1,"account_id":"owner-id","entries":[\(entries)],"needs_preparation":[]}
                """
            return (HTTPResponse(status: .ok, headerFields: headers), HTTPBody(manifest))
        case "/app-api/cards/offline/records":
            let data = try await Data(collecting: #require(body), upTo: 100_000)
            let request = try JSONDecoder().decode(RecordsRequest.self, from: data)
            let batch = request.entries.map(\.id)
            batches.append(batch)
            if interruptSecondBatch, batches.count == 2 {
                needsManifest = true
                throw URLError(.notConnectedToInternet)
            }
            if cards {
                let game = catalogSearch ? "pokemon" : "one_piece"
                let number = catalogSearch ? "072/071" : "OP01-001"
                let setName = catalogSearch ? "Wild Force" : "Romance Dawn"
                let identifiers =
                    catalogSearch
                    ? #","search_identifiers":[{"set_ids":["sv5m_ja"],"collector_number":"72","printed_number":"072/071"}]"#
                    : ""
                let rows = batch.map { id in
                    """
                    {"id":"\(id)","game":"\(game)","name":"Saved card","set_name":"\(setName)",
                    "card_number":"\(number)","notes":null,"purchases":[],"purchase_price_change_percent":null,
                    "created_at":"2026-07-20T10:30:00.000Z","updated_at":"2026-07-20T10:30:00.000Z",
                    "price":{"card_id":"\(id)","status":"no_price"}\(identifiers)}
                    """
                }
                return (
                    HTTPResponse(status: .ok, headerFields: headers),
                    HTTPBody("{\"cards\":[\(rows.joined(separator: ","))],\"collections\":[]}")
                )
            }
            let collections =
                batch
                .map { id in
                    """
                    {"id":"\(id)","name":"\(id)","is_unfiled":false,"kind":"\(CollectionKind.regular.rawValue)","revision":0,"columns":1,"rows":1,"pages":[]}
                    """
                }
                .joined(separator: ",")
            let records = """
                {"cards":[],"collections":[\(collections)]}
                """
            return (HTTPResponse(status: .ok, headerFields: headers), HTTPBody(records))
        default:
            return (HTTPResponse(status: .notFound), nil)
        }
    }
}
