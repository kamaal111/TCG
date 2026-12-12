import Foundation
import KamaalLogger
import TCGDomain
import TCGUtils

public struct CatalogSetReference: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct CatalogSetProgress: Codable, Hashable, Sendable {
    public let collected: Int
    public let total: Int

    public init(collected: Int, total: Int) {
        self.collected = collected
        self.total = total
    }
}

public struct CatalogSetSummary: Codable, Hashable, Sendable, Identifiable {
    public let set: CatalogSetReference
    public let logo: URL?
    public let symbol: URL?
    public let language: String?
    public let releaseDate: Date?
    public let progress: CatalogSetProgress

    public var id: String { self.set.id }

    public init(
        set: CatalogSetReference,
        logo: URL?,
        symbol: URL?,
        language: String?,
        releaseDate: Date?,
        progress: CatalogSetProgress
    ) {
        self.set = set
        self.logo = logo
        self.symbol = symbol
        self.language = language
        self.releaseDate = releaseDate
        self.progress = progress
    }
}

public struct CatalogSetCard: Codable, Hashable, Sendable, Identifiable {
    public struct Printing: Codable, Hashable, Sendable {
        public let key: String
        public let variantName: String?
        public let variantIndex: Int?

        public init(key: String, variantName: String?, variantIndex: Int?) {
            self.key = key
            self.variantName = variantName
            self.variantIndex = variantIndex
        }
    }

    public let number: String
    public let printedNumber: String
    public let name: String
    public let imageURL: URL?
    public let owned: Bool
    public let printing: Printing?

    public var id: String { printing?.key ?? number }

    public init(number: String, printedNumber: String, name: String, imageURL: URL?, owned: Bool, printing: Printing?) {
        self.number = number
        self.printedNumber = printedNumber
        self.name = name
        self.imageURL = imageURL
        self.owned = owned
        self.printing = printing
    }
}

public struct CatalogSetPage<Entry: Sendable>: Sendable {
    public let entries: [Entry]
    public let nextCursor: String?
}

extension CatalogSetPage: Encodable where Entry: Encodable {}
extension CatalogSetPage: Decodable where Entry: Decodable {}

public struct CatalogChecklistPage: Codable, Sendable {
    public let availableRarities: Set<String>?
    public let availableIllustrators: Set<String>?
    public let cards: CatalogSetPage<CatalogSetCard>
    public let set: CatalogSetSummary

}

public enum CatalogChecklistFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all, missing, owned

    public var id: Self { self }
}

public enum CatalogChecklistOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case ascending = "asc"
    case descending = "desc"

    public var id: Self { self }

    public var sort: CardListSort {
        self == .ascending ? .collectorNumberAscending : .collectorNumberDescending
    }

    public init?(sort: CardListSort) {
        guard let order = Self.allCases.first(where: { $0.sort == sort }) else { return nil }
        self = order
    }
}

public enum CatalogSetsError: Error, Equatable, Sendable {
    case invalidRequest([TCGClientValidationIssue])
    case unauthorized
    case notFound
    case unavailable
}

public enum CatalogSetListSection: String, Codable, Hashable, Sendable {
    case all
    case inProgress = "in_progress"
    case allSets = "all_sets"
}

public enum CatalogSetListOptions {
    public static let ownedOnly = ListOptionKey<Bool>.flag("owned_only")
    public static let ownedCount = "owned_count"
}

public protocol TCGSetsClient: Sendable {
    func list(
        game: ClientCardGame,
        query: String?,
        section: CatalogSetListSection,
        options: ListOptions,
        cursor: String?
    ) async -> Result<CatalogSetPage<CatalogSetSummary>, CatalogSetsError>

    func checklist(
        game: ClientCardGame,
        setID: String,
        query: String?,
        filter: CatalogChecklistFilter,
        sort: CardListSort,
        rarity: CardFilterSelection,
        illustrators: CardFilterSelection,
        cursor: String?
    ) async -> Result<CatalogChecklistPage, CatalogSetsError>

    func detail(
        game: ClientCardGame,
        setID: String,
        number: String,
        printingKey: String?
    ) async -> Result<[PricedCard], CatalogSetsError>
}

extension TCGSetsClient {
    public func checklist(
        game: ClientCardGame,
        setID: String,
        query: String?,
        filter: CatalogChecklistFilter,
        sort: CardListSort,
        rarity: CardFilterSelection,
        cursor: String?
    ) async -> Result<CatalogChecklistPage, CatalogSetsError> {
        await checklist(
            game: game,
            setID: setID,
            query: query,
            filter: filter,
            sort: sort,
            rarity: rarity,
            illustrators: .init(labels: []),
            cursor: cursor
        )
    }

    public func checklist(
        game: ClientCardGame,
        setID: String,
        query: String?,
        filter: CatalogChecklistFilter,
        order: CatalogChecklistOrder,
        rarity: CardFilterSelection,
        cursor: String?
    ) async -> Result<CatalogChecklistPage, CatalogSetsError> {
        await checklist(
            game: game,
            setID: setID,
            query: query,
            filter: filter,
            sort: order.sort,
            rarity: rarity,
            cursor: cursor
        )
    }

    public func detail(game: ClientCardGame, setID: String, number: String) async -> Result<
        [PricedCard], CatalogSetsError
    > {
        await detail(game: game, setID: setID, number: number, printingKey: nil)
    }
}

struct TCGSetsClientImpl: TCGSetsClient {
    private static let diagnostics = TCGLogging.logger(from: RequestDiagnosticsMiddleware.self)
    private let client: Client

    init(client: Client) {
        self.client = client
    }

    func list(
        game: ClientCardGame,
        query: String?,
        section: CatalogSetListSection,
        options: ListOptions,
        cursor: String?
    ) async -> Result<CatalogSetPage<CatalogSetSummary>, CatalogSetsError> {
        let selectedSection = section == .allSets && options[CatalogSetListOptions.ownedOnly] ? .inProgress : section
        let context: [LogField] = [
            .init("game", game.rawValue, privacy: .public),
            .init("section", section.rawValue, privacy: .public),
            .init("page", cursor == nil ? "first" : "next", privacy: .public),
        ]
        return await perform(operation: "sets.list", context: context) {
            let response = try await client.getAppApiSets(
                query: .init(
                    game: game == .pokemon ? .pokemon : .onePiece,
                    query: query,
                    languages: ClientCardLanguage.queryParameter(options[ClientCardLanguage.selectionKey]),
                    section: .init(rawValue: selectedSection.rawValue),
                    sort: options.sort.flatMap { .init(rawValue: $0.wireValue) },
                    cursor: cursor,
                    view: .printings
                )
            )
            switch response {
            case .ok(let response):
                let body = try response.body.json
                return .success(.init(entries: body.entries.map(Self.makeSummary), nextCursor: body.nextCursor))
            case .badRequest(let response):
                return .failure(
                    .invalidRequest(
                        TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)
                    )
                )
            case .unauthorized: return .failure(.unauthorized)
            case .notFound: return .failure(.notFound)
            case .serviceUnavailable, .undocumented: return .failure(.unavailable)
            }
        }
    }

    func checklist(
        game: ClientCardGame,
        setID: String,
        query: String?,
        filter: CatalogChecklistFilter,
        sort: CardListSort,
        rarity: CardFilterSelection,
        illustrators: CardFilterSelection,
        cursor: String?
    ) async -> Result<CatalogChecklistPage, CatalogSetsError> {
        let context: [LogField] = [
            .init("game", game.rawValue, privacy: .public),
            .init("filter", filter.rawValue, privacy: .public),
            .init("page", cursor == nil ? "first" : "next", privacy: .public),
        ]
        return await perform(operation: "sets.checklist", context: context) {
            let response = try await client.getAppApiSetChecklist(
                path: .init(game: game == .pokemon ? .pokemon : .onePiece, setId: setID),
                query: .init(
                    sort: .init(rawValue: sort.rawValue),
                    filter: .init(rawValue: filter.rawValue),
                    rarity: rarity.queryParameters,
                    illustrator: illustrators.queryParameters,
                    order: nil,
                    query: query,
                    cursor: cursor,
                    view: .printings
                )
            )
            switch response {
            case .ok(let response):
                let body = try response.body.json
                let entries = body.entries.map { card in
                    CatalogSetCard(
                        number: card.number,
                        printedNumber: card.printedNumber,
                        name: card.name,
                        imageURL: card.imageUrl.flatMap(URL.init(string:)),
                        owned: card.owned,
                        printing: card.printingKey.map {
                            .init(key: $0, variantName: card.variantName, variantIndex: card.variantIndex)
                        }
                    )
                }
                return .success(
                    .init(
                        availableRarities: body.availableRarities.map { Set($0) },
                        availableIllustrators: body.availableIllustrators.map { Set($0) },
                        cards: .init(entries: entries, nextCursor: body.nextCursor),
                        set: Self.makeSummary(body.set)
                    )
                )
            case .badRequest(let response):
                return .failure(
                    .invalidRequest(
                        TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)
                    )
                )
            case .unauthorized: return .failure(.unauthorized)
            case .notFound: return .failure(.notFound)
            case .serviceUnavailable, .undocumented: return .failure(.unavailable)
            }
        }
    }

    func detail(
        game: ClientCardGame,
        setID: String,
        number: String,
        printingKey: String?
    ) async -> Result<[PricedCard], CatalogSetsError> {
        let context: [LogField] = [
            .init("game", game.rawValue, privacy: .public)
        ]
        return await perform(operation: "sets.card_detail", context: context) {
            let response = try await client.getAppApiSetCardDetail(
                path: .init(game: game == .pokemon ? .pokemon : .onePiece, setId: setID, number: number),
                query: .init(printingKey: printingKey)
            )
            switch response {
            case .ok(let response):
                let body = try response.body.json
                return .success(body.printings.map(PricedCardMapper.makePricedCard))
            case .badRequest(let response):
                return .failure(
                    .invalidRequest(
                        TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)
                    )
                )
            case .unauthorized: return .failure(.unauthorized)
            case .notFound: return .failure(.notFound)
            case .serviceUnavailable, .undocumented: return .failure(.unavailable)
            }
        }
    }

    private func perform<Value: Sendable>(
        operation: String,
        context: [LogField],
        request: () async throws -> Result<Value, CatalogSetsError>
    ) async -> Result<Value, CatalogSetsError> {
        let scope = RequestDiagnosticsMiddleware.Context(operation: operation, fields: context)
        return await RequestDiagnosticsMiddleware.$context.withValue(scope) {
            do {
                return try await request()
            } catch {
                RequestDiagnosticsMiddleware.processingFailure(error, operation: operation, logger: Self.diagnostics)
                return .failure(.unavailable)
            }
        }
    }

    private static func makeSummary(_ set: Components.Schemas.SetSummary) -> CatalogSetSummary {
        CatalogSetSummary(
            set: .init(id: set.id, name: set.name),
            logo: set.logo.flatMap(URL.init(string:)),
            symbol: set.symbol.flatMap(URL.init(string:)),
            language: set.language,
            releaseDate: set.releaseDate.flatMap(Self.parseReleaseDate),
            progress: .init(collected: set.collected, total: set.total)
        )
    }

    private static func parseReleaseDate(_ value: String) -> Date? {
        let format = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().dateSeparator(.dash)
        guard let date = try? format.parse(value), format.format(date) == value else { return nil }
        return date
    }
}
