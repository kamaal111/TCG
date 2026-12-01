import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import TCGClient

struct TCGSetsClientTests {
    @Test(arguments: [
        ("Erika’s Oddish", "&query=Erika%E2%80%99s%20Oddish"),
        (nil, ""),
    ])
    func `Checklist request sends search, filters and cursor and decodes ownership`(
        query: String?,
        queryParameter: String
    ) async throws {
        let transport = SetsRequestTransport(
            status: .ok,
            json: """
                {
                    "entries": [{"number":"2","printed_number":"002/295","name":"Ivysaur","owned":false}],
                    "next_cursor": "next",
                    "available_rarities": ["Common", "Secret Rare"],
                    "set": {"id":"me2pt5","name":"Ascended Heroes","collected":184,"total":295}
                }
                """
        )
        let client = try TCGSetsClientImpl(
            client: Client(
                serverURL: #require(URL(string: "https://example.com")),
                transport: transport
            )
        )
        let result = await client.checklist(
            game: .pokemon,
            setID: "me2pt5",
            query: query,
            filter: .missing,
            order: .descending,
            rarity: .init(labels: ["Secret Rare"]),
            cursor: "first"
        )
        let page = try result.get()
        let request = try #require(await transport.request)
        #expect(request.method == .get)
        let filters = "filter=missing&rarity=Secret%20Rare&order=desc"
        #expect(
            request.path
                == "/app-api/sets/pokemon/me2pt5/cards?\(filters)\(queryParameter)&cursor=first"
        )
        #expect(await transport.operationID == "getAppApiSetChecklist")
        #expect(page.set.progress == .init(collected: 184, total: 295))
        #expect(page.cards.nextCursor == "next")
        #expect(page.availableRarities == ["Common", "Secret Rare"])
        #expect(page.cards.entries.first?.owned == false)
    }

    @Test
    func `Catalog rejects unauthenticated requests`() async throws {
        let transport = SetsRequestTransport(
            status: .unauthorized,
            json: #"{"message":"Unauthorized","code":"UNAUTHORIZED"}"#
        )
        let client = try TCGSetsClientImpl(
            client: Client(
                serverURL: #require(URL(string: "https://example.com")),
                transport: transport
            )
        )
        let result = await client.list(game: .onePiece, query: nil, inProgress: false, cursor: nil)
        #expect(throws: CatalogSetsError.unauthorized) { try result.get() }
    }
}

private actor SetsRequestTransport: ClientTransport {
    let status: HTTPResponse.Status
    let json: String
    private(set) var request: HTTPRequest?
    private(set) var operationID: String?

    init(status: HTTPResponse.Status, json: String) {
        self.status = status
        self.json = json
    }

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        self.request = request
        self.operationID = operationID
        return (HTTPResponse(status: status, headerFields: [.contentType: "application/json"]), HTTPBody(json))
    }
}
