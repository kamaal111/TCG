import SwiftUI
import TCGDesignSystem
import TCGDomain
import TCGListSupport
import TCGSnapshotTesting
import TCGTestUtils
import TCGUtils
import Testing

@testable import TCGClient
@testable import TCGSets

@Suite("Sets Screen Snapshots", .serialized, .tags(.snapshot))
@MainActor
struct TCGSetsScreenSnapshotTests {
    private let ascendedHeroes = CatalogSetSummary(
        set: .init(id: "me2pt5", name: "Ascended Heroes"),
        logo: nil,
        symbol: nil,
        language: "en",
        releaseDate: Calendar(identifier: .gregorian)
            .date(from: .init(timeZone: .gmt, year: 2026, month: 1, day: 30)),
        progress: .init(collected: 184, total: 295)
    )

    @Test
    func `Shows centered loading before the first page of sets`() async {
        let model = TCGSetsScreenModel(debounce: .zero)
        let sets = TCGSets(
            client: SetsSnapshotClient(ascendedHeroes: ascendedHeroes, cards: []),
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        #expect(!model.page(for: .all).hasLoaded)
        await assertScreenSnapshot(
            testName: #function,
            fileID: #fileID,
            file: #filePath,
            line: #line,
            column: #column
        ) {
            setBrowser(model: model, sets: sets)
        }
    }

    @Test
    func `Shows progress in the set browser`() async {
        let model = TCGSetsScreenModel(debounce: .zero)
        let sets = TCGSets(
            client: SetsSnapshotClient(ascendedHeroes: ascendedHeroes, cards: []),
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        await model.search(model.request(game: .pokemon, collectionRevision: 0), using: sets)
        #expect(model.page(for: .inProgress).entries.map(\.id) == ["me2pt5", "svp"])
        #expect(model.page(for: .all).entries.map(\.id) == ["me3"])
        await assertScreenSnapshot(
            testName: #function,
            fileID: #fileID,
            file: #filePath,
            line: #line,
            column: #column
        ) {
            setBrowser(model: model, sets: sets)
        }
    }

    @Test
    func `Shows an active Japanese language filter in the set browser`() async {
        let model = TCGSetsScreenModel(debounce: .zero)
        let sets = TCGSets(
            client: SetsSnapshotClient(ascendedHeroes: ascendedHeroes, cards: []),
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        model.setLanguages(["ja"], for: .pokemon)
        await model.search(model.request(game: .pokemon, collectionRevision: 0), using: sets)
        #expect(model.page(for: .allSets).entries.map(\.id) == ["xy2_ja"])
        await assertScreenSnapshot(
            testName: #function,
            fileID: #fileID,
            file: #filePath,
            line: #line,
            column: #column
        ) {
            setBrowser(model: model, sets: sets)
        }
    }

    @Test
    func `Shows owned and missing cards in collector order`() async {
        let imageURL = URL(string: "https://example.com/preview.png")
        let cards: [CatalogSetCard] = [
            .init(
                number: "1",
                printedNumber: "001/217",
                name: "Erika’s Oddish",
                imageURL: imageURL,
                owned: true,
                printing: .init(key: "oddish-first", variantName: nil, variantIndex: 1)
            ),
            .init(
                number: "1",
                printedNumber: "001/217",
                name: "Erika’s Oddish",
                imageURL: imageURL,
                owned: false,
                printing: .init(key: "oddish-second", variantName: nil, variantIndex: 2)
            ),
            .init(
                number: "2",
                printedNumber: "002/217",
                name: "Erika’s Gloom",
                imageURL: imageURL,
                owned: false,
                printing: nil
            ),
            .init(
                number: "3",
                printedNumber: "003/217",
                name: "Erika’s Vileplume ex",
                imageURL: nil,
                owned: true,
                printing: nil
            ),
        ]
        let destination = CatalogSetDestination(game: .pokemon, set: ascendedHeroes.set)
        let sets = TCGSets(
            client: SetsSnapshotClient(ascendedHeroes: ascendedHeroes, cards: cards),
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = SetChecklistScreenModel(destination: destination, sets: sets, debounce: .zero)
        await model.search(model.request(collectionRevision: 0))
        #expect(model.page.entries.map(\.printedNumber) == ["001/217", "001/217", "002/217", "003/217"])
        #expect(model.availableIllustrators == ["Ken Sugimori", "Mitsuhiro Arita"])
        await assertScreenSnapshot(
            testName: #function,
            fileID: #fileID,
            file: #filePath,
            line: #line,
            column: #column
        ) {
            NavigationStack(path: .constant([destination])) {
                Color.clear
                    .navigationDestination(for: CatalogSetDestination.self) { _ in
                        SetChecklistScreen(
                            model: model,
                            isVisible: false,
                            collectionRevision: 0,
                            onWishlistMembershipChange: { _, _ in }
                        ) { _, _ in EmptyView() }
                    }
            }
            .cardImageLoader(PreviewCardImageLoader(outcome: .success))
            .environment(\.timeZone, TimeZone(identifier: "America/Los_Angeles") ?? .gmt)
        }
    }

    private func setBrowser(model: TCGSetsScreenModel, sets: TCGSets) -> some View {
        TCGSetsScreen(
            gameSelection: TCGGameSelection(preferences: nil),
            path: .constant([]),
            isVisible: false,
            collectionRevision: 0,
            model: model,
            onWishlistMembershipChange: { _, _ in }
        ) { _, _ in EmptyView() }
        .tcgSets(sets)
        .environment(\.tcgSettingsPresentation, .constant(false))
    }
}

private struct SetsSnapshotClient: TCGSetsClient {
    let ascendedHeroes: CatalogSetSummary
    let cards: [CatalogSetCard]

    func list(
        game: ClientCardGame,
        query: String?,
        section: CatalogSetListSection,
        options: ListOptions,
        cursor: String?
    ) async -> Result<CatalogSetPage<CatalogSetSummary>, CatalogSetsError> {
        if options[ClientCardLanguage.selectionKey] == ["ja"] {
            return .success(
                .init(
                    entries: [
                        .init(
                            set: .init(id: "xy2_ja", name: "Wild Blaze"),
                            logo: nil,
                            symbol: nil,
                            language: "ja",
                            releaseDate: nil,
                            progress: .init(collected: 0, total: 80)
                        )
                    ],
                    nextCursor: nil
                )
            )
        }
        if section == .inProgress || options[CatalogSetListOptions.ownedOnly] {
            let promos = CatalogSetSummary(
                set: .init(id: "svp", name: "Scarlet & Violet Promos"),
                logo: nil,
                symbol: nil,
                language: "en",
                releaseDate: nil,
                progress: .init(collected: 5, total: 5)
            )
            return .success(.init(entries: [ascendedHeroes, promos], nextCursor: nil))
        }
        let perfectOrder = CatalogSetSummary(
            set: .init(id: "me3", name: "Perfect Order"),
            logo: nil,
            symbol: nil,
            language: "en",
            releaseDate: nil,
            progress: .init(collected: 0, total: 124)
        )
        return .success(.init(entries: [perfectOrder], nextCursor: nil))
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
        .success(
            .init(
                availableRarities: ["Common", "Rare"],
                availableIllustrators: ["Ken Sugimori", "Mitsuhiro Arita"],
                cards: .init(entries: cards, nextCursor: nil),
                set: ascendedHeroes
            )
        )
    }

    func detail(
        game: ClientCardGame,
        setID: String,
        number: String,
        printingKey: String?
    ) async -> Result<[PricedCard], CatalogSetsError> {
        .failure(.unavailable)
    }
}
