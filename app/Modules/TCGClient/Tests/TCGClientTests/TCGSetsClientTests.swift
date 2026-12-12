import Foundation
import HTTPTypes
import OpenAPIRuntime
import TCGDomain
import Testing

@testable import TCGClient

struct TCGSetsClientTests {
    @Test
    func `Set list sends a partial language selection`() async throws {
        let transport = SetsRequestTransport(
            status: .ok,
            json: """
                {"entries":[],"next_cursor":null}
                """
        )
        let client = try TCGSetsClientImpl(
            client: Client(serverURL: #require(URL(string: "https://example.com")), transport: transport)
        )
        var options = ListOptions()
        options[ClientCardLanguage.selectionKey] = ["ja"]
        let result = await client.list(game: .pokemon, query: nil, section: .allSets, options: options, cursor: nil)
        #expect(try result.get().entries.isEmpty)
        let request = try #require(await transport.request)
        let path = try #require(request.path)
        let components = try #require(URLComponents(string: path))
        #expect(components.queryItems?.first(where: { $0.name == "languages" })?.value == "ja")
    }

    @Test(arguments: [ListSortSelection.Direction.ascending, .descending])
    func `Set list sends section and owned-count sort and decodes progress and release dates`(
        direction: ListSortSelection.Direction
    ) async throws {
        let transport = SetsRequestTransport(
            status: .ok,
            json: """
                {
                    "entries": [
                        {"id":"op01","name":"Romance Dawn","collected":2,"total":10,"release_date":"2022-12-02"},
                        {"id":"op02","name":"Paramount War","collected":0,"total":10},
                        {"id":"op03","name":"Pillars of Strength","collected":0,"total":10,"release_date":"2023-02-31"}
                    ],
                    "next_cursor": "next"
                }
                """
        )
        let client = try TCGSetsClientImpl(
            client: Client(serverURL: #require(URL(string: "https://example.com")), transport: transport)
        )
        var selection = ListOptions()
        selection.sort = .init(field: CatalogSetListOptions.ownedCount, direction: direction)
        selection[CatalogSetListOptions.ownedOnly] = true
        let result = await client.list(
            game: .onePiece,
            query: "Dawn",
            section: .allSets,
            options: selection,
            cursor: "first"
        )
        let page = try result.get()
        let request = try #require(await transport.request)
        #expect(request.method == .get)
        let path = try #require(request.path)
        let components = try #require(URLComponents(string: path))
        #expect(components.path == "/app-api/sets")
        #expect(components.queryItems?.first(where: { $0.name == "section" })?.value == "in_progress")
        #expect(
            components.queryItems?.first(where: { $0.name == "sort" })?.value == "owned_count_\(direction.rawValue)"
        )
        #expect(components.queryItems?.first(where: { $0.name == "cursor" })?.value == "first")
        #expect(
            Set(components.queryItems?.map(\.name) ?? []) == ["game", "query", "section", "sort", "cursor", "view"]
        )
        #expect(await transport.operationID == "getAppApiSets")
        #expect(page.entries.map(\.id) == ["op01", "op02", "op03"])
        #expect(page.entries.first?.progress == .init(collected: 2, total: 10))
        let releaseDate = try Date.ISO8601FormatStyle().parse("2022-12-02T00:00:00Z")
        #expect(page.entries.map(\.releaseDate) == [releaseDate, nil, nil])
        #expect(page.nextCursor == "next")
    }

    @Test(arguments: [
        ("Erika’s Oddish", "&query=Erika%E2%80%99s%20Oddish"),
        (nil, ""),
    ])
    func `Checklist request sends search, filters and cursor and decodes ownership and the release date`(
        query: String?,
        queryParameter: String
    ) async throws {
        let names: Set<String> = ["Ken Sugimori", "Mitsuhiro Arita"]
        let metadata = query == nil ? "" : #""available_illustrators": ["Ken Sugimori", "Mitsuhiro Arita"],"#
        let transport = SetsRequestTransport(
            status: .ok,
            json: """
                {
                    "entries": [
                        {
                            "number": "2",
                            "printed_number": "002/295",
                            "name": "Ivysaur",
                            "owned": false,
                            "printing_key": "1111111111111111111111111111111111111111111111111111111111111111",
                            "variant_index": 1
                        },
                        {
                            "number": "2",
                            "printed_number": "002/295",
                            "name": "Ivysaur",
                            "owned": false,
                            "printing_key": "2222222222222222222222222222222222222222222222222222222222222222",
                            "variant_index": 2
                        }
                    ],
                    "next_cursor": "next",
                    "available_rarities": ["Common", "Secret Rare"],
                    \(metadata)
                    "set": {
                        "id":"me2pt5",
                        "name":"Ascended Heroes",
                        "collected":184,
                        "total":295,
                        "release_date":"2026-01-30"
                    }
                }
                """
        )
        let client = try TCGSetsClientImpl(
            client: Client(
                serverURL: #require(URL(string: "https://example.com")),
                transport: transport
            )
        )
        let sort: CardListSort = query == nil ? .priceAscending : .collectorNumberDescending
        let result = await client.checklist(
            game: .pokemon,
            setID: "me2pt5",
            query: query,
            filter: .missing,
            sort: sort,
            rarity: .init(labels: ["Secret Rare"]),
            illustrators: .init(labels: query == nil ? [] : names),
            cursor: "first"
        )
        let page = try result.get()
        let request = try #require(await transport.request)
        #expect(request.method == .get)
        let filters = "sort=\(sort.rawValue)&filter=missing&rarity=Secret%20Rare"
        let illustratorParameters = query == nil ? "" : "&illustrator=Ken%20Sugimori&illustrator=Mitsuhiro%20Arita"
        #expect(
            request.path
                == "/app-api/sets/pokemon/me2pt5/cards?\(filters)\(illustratorParameters)\(queryParameter)&cursor=first&view=printings"
        )
        #expect(await transport.operationID == "getAppApiSetChecklist")
        #expect(page.set.progress == .init(collected: 184, total: 295))
        let releaseDate = try Date.ISO8601FormatStyle().parse("2026-01-30T00:00:00Z")
        #expect(page.set.releaseDate == releaseDate)
        #expect(page.cards.nextCursor == "next")
        #expect(page.availableRarities == ["Common", "Secret Rare"])
        #expect(page.availableIllustrators == (query == nil ? nil : names))
        #expect(page.cards.entries.map(\.owned) == [false, false])
        #expect(page.cards.entries.map(\.number) == ["2", "2"])
        #expect(Set(page.cards.entries.map(\.id)).count == 2)
        #expect(page.cards.entries.compactMap { $0.printing?.variantIndex } == [1, 2])
    }

    @Test
    func `Detail requests pricing for the selected printing`() async throws {
        let transport = SetsRequestTransport(
            status: .ok,
            json: """
                {
                    "printings": []
                }
                """
        )
        let client = try TCGSetsClientImpl(
            client: Client(serverURL: #require(URL(string: "https://example.com")), transport: transport)
        )
        let key = String(repeating: "a", count: 64)
        let result = await client.detail(game: .onePiece, setID: "op01", number: "OP01-016", printingKey: key)
        #expect(try result.get().isEmpty)
        let request = try #require(await transport.request)
        #expect(request.method == .get)
        #expect(request.path == "/app-api/sets/one_piece/op01/cards/OP01-016?printing_key=\(key)")
        #expect(await transport.operationID == "getAppApiSetCardDetail")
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
        let result = await client.list(game: .onePiece, query: nil, section: .all, options: .init(), cursor: nil)
        #expect(throws: CatalogSetsError.unauthorized) { try result.get() }
        let request = try #require(await transport.request)
        #expect(request.path == "/app-api/sets?game=one_piece&section=all&view=printings")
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
