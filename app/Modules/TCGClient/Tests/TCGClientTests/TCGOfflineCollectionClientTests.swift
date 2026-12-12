import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import TCGClient

struct TCGOfflineCollectionClientTests {
    @Test func `Decodes downloaded aliases and preserves the name in the local record`() async throws {
        let transport = OfflineTransport(
            status: .ok,
            response: """
                {"cards":[\(shiftryOwnedCardJSON)],"collections":[]}
                """
        )
        let records = try await makeClient(transport).records([])
        let card = try #require(records.cards.first?.card)
        let stored = try JSONDecoder().decode(Card.self, from: JSONEncoder().encode(card))
        #expect(stored.matchesSearch("Shiftry"))
        #expect(stored.matchesSearch("ダーテング"))
        #expect(stored.name == "ダーテング")
    }

    @Test func `Retains downloaded card language after reopening`() async throws {
        let cardJSON = shiftryOwnedCardJSON.dropLast()
        let transport = OfflineTransport(
            status: .ok,
            response: """
                {"cards":[\(cardJSON),"language":"ja"}],"collections":[]}
                """
        )
        let records = try await makeClient(transport).records([])
        let stored = try JSONDecoder().decode([CardWithPrice].self, from: JSONEncoder().encode(records.cards))
        let card = try #require(stored.first?.card)
        #expect(card.language == "ja")
        #expect(ClientCardLanguage.supported(for: card.game).contains(.japanese))
    }

    @Test(arguments: [
        ("No.072", true),
        ("No 072", true),
        ("#72", true),
        ("№072", true),
        ("Ｎｏ．０７２", true),
        ("Shiftry #072", true),
        ("ダーテング No.072", true),
        ("#072/071", true),
        ("072 071", true),
        ("Pikachu #72", false),
        ("#172", false),
        ("#072/165", false),
        ("#072/71", false),
        ("ProjectNo.072", false),
        ("#rare", false),
        ("No.", false),
        ("#OP09-072", false),
    ])
    func `Searches downloaded Pokémon by number format`(query: String, matches: Bool) async throws {
        let transport = OfflineTransport(
            status: .ok,
            response: """
                {"cards":[\(shiftryOwnedCardJSON)],"collections":[]}
                """
        )
        let records = try await makeClient(transport).records([])
        let card = try #require(records.cards.first?.card)
        let stored = try JSONDecoder().decode(Card.self, from: JSONEncoder().encode(card))

        #expect(stored.matchesSearch(query) == matches)
    }

    @Test func `Sends the previous ETag and accepts a bodyless 304`() async throws {
        let transport = OfflineTransport(status: .notModified, response: nil)
        let client = makeClient(transport)

        let result = try await client.manifest(etag: "\"previous\"")

        #expect(result == nil)
        let request = try #require(await transport.request)
        #expect(request.method == .get)
        #expect(request.path == "/app-api/cards/offline/manifest")
        #expect(request.headerFields[.ifNoneMatch] == "\"previous\"")
    }

    @Test func `Searches a downloaded Pokémon by catalog set code and promo alias after reopening`() async throws {
        let shiftry = shiftryOwnedCardJSON.dropLast()
        let pikachu =
            shiftryOwnedCardJSON
            .replacingOccurrences(
                of: "00000000-0000-4000-8000-000000000001",
                with: "00000000-0000-4000-8000-000000000002"
            )
            .replacingOccurrences(of: "ダーテング", with: "ピカチュウ")
            .replacingOccurrences(of: "Shiftry", with: "Pikachu")
            .replacingOccurrences(of: "072/071", with: "265")
            .dropLast()
        let transport = OfflineTransport(
            status: .ok,
            response: """
                {"cards":[\(shiftry),
                  "search_identifiers":[{"set_ids":["sv5m_ja"],"collector_number":"72","printed_number":"072/071"}]
                },\(pikachu),
                  "search_identifiers":[{"set_ids":["swshp_ja"],"collector_number":"265","printed_number":"265"}]
                }],"collections":[]}
                """
        )
        let records = try await makeClient(transport).records([])
        let downloaded = try #require(records.cards.first)
        let reopened = try JSONDecoder().decode([CardWithPrice].self, from: JSONEncoder().encode(records.cards))
        let setPrinting = try #require(reopened.first)
        let promoPrinting = try #require(reopened.last)

        #expect(reopened.count == 2)
        #expect(setPrinting.matchesSearch("sv5m_ja #072/071"))
        #expect(setPrinting.matchesSearch("sv5m 72"))
        #expect(!setPrinting.matchesSearch("sv5m_en #072/071"))
        #expect(promoPrinting.matchesSearch("265/S-P"))
        #expect(promoPrinting.matchesSearch("swshp_ja 265/S-P"))
        #expect(!promoPrinting.matchesSearch("sv5m_ja 265/S-P"))
        #expect(!promoPrinting.matchesSearch("Shiftry 265/S-P"))
        #expect(!downloaded.card.matchesSearch("sv5m_ja #072/071"))
    }

    @Test func `Decodes the server account and sends only selected manifest entries`() async throws {
        let manifestBody = """
            {
              "version": 1,
              "account_id": "owner-id",
              "entries": [
                {"kind": "card", "id": "00000000-0000-4000-8000-000000000001",
                 "hash": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}
              ],
              "needs_preparation": []
            }
            """
        let manifestClient = makeClient(OfflineTransport(status: .ok, response: manifestBody))
        let received = try await manifestClient.manifest(etag: nil)
        let manifest = try #require(received)
        #expect(manifest.etag == "\"current\"")
        #expect(manifest.accountID == "owner-id")
        #expect(manifest.entries.map(\.id) == [ClientTestIDs.primary])

        let recordsTransport = OfflineTransport(
            status: .ok,
            response: """
                {"cards": [], "collections": []}
                """
        )
        let records = try await makeClient(recordsTransport).records(manifest.entries)

        #expect(records.cards.isEmpty)
        #expect(records.collections.isEmpty)
        let request = try #require(await recordsTransport.request)
        #expect(request.method == .post)
        #expect(request.path == "/app-api/cards/offline/records")
        let body = try #require(await recordsTransport.body)
        let payload = try JSONDecoder()
            .decode(
                Operations.GetOfflineCollectionRecords.Input.Body.JsonPayload.self,
                from: body
            )
        #expect(payload.entries.map(\.id) == [UUIDCoding.encode(ClientTestIDs.primary)])
        #expect(payload.entries.map(\.hash) == manifest.entries.map(\.hash))
    }

    @Test func `Maps a stale record request to a refreshable conflict`() async throws {
        let client = makeClient(
            OfflineTransport(
                status: .conflict,
                response: """
                    {"message": "Changed", "code": "OFFLINE_COLLECTION_CHANGED"}
                    """
            )
        )

        await #expect(throws: OfflineCollectionError.changed) { try await client.records([]) }
    }

    private func makeClient(_ transport: OfflineTransport) -> TCGOfflineCollectionClient {
        TCGOfflineCollectionClient(
            client: Client(
                serverURL: URL(filePath: "/"),
                configuration: .init(dateTranscoder: .iso8601WithFractionalSeconds),
                transport: transport,
                middlewares: [OfflineManifestETagMiddleware()]
            )
        )
    }
}

private actor OfflineTransport: ClientTransport {
    let status: HTTPResponse.Status
    let response: String?
    var request: HTTPRequest?
    var body: Data?

    init(status: HTTPResponse.Status, response: String?) {
        self.status = status
        self.response = response
    }

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (
        HTTPResponse, HTTPBody?
    ) {
        self.request = request
        if let body { self.body = try await Data(collecting: body, upTo: 10_000) }
        return (
            HTTPResponse(status: status, headerFields: [.contentType: "application/json", .eTag: "\"current\""]),
            response.map { HTTPBody($0) }
        )
    }
}
