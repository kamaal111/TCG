import Foundation
import KamaalLogger
import TCGDomain
import TCGUtils
import Testing

@testable import TCGClient
@testable import TCGSets

@MainActor
struct TCGSetsScreenModelTests {
    private let destination = CatalogSetDestination(game: .pokemon, set: .init(id: "me2pt5", name: "Ascended Heroes"))

    @Test
    func `Shows the empty state only when neither set section has results`() async {
        let client = SetsModelTestClient(checklistContinuation: .succeed)
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = TCGSetsScreenModel(debounce: .zero)
        #expect(!model.showsNoSets)
        #expect(model.showsOtherSets)

        model.query = "My match"
        await model.search(model.request(game: .pokemon, collectionRevision: 0), using: sets)
        #expect(model.showsMySets)
        #expect(!model.showsOtherSets)
        #expect(!model.showsNoSets)

        model.query = "No match"
        await model.search(model.request(game: .pokemon, collectionRevision: 0), using: sets)
        #expect(!model.showsMySets)
        #expect(model.showsOtherSets)
        #expect(model.showsNoSets)
    }

    @Test
    func `Legacy set-list cache keys decode separately from current keys`() throws {
        let legacy = Data(#"{"list":{"game":"pokemon","query":"Ascended","inProgress":false}}"#.utf8)
        let decoded = try JSONDecoder().decode(TCGSets.Scope.self, from: legacy)

        #expect(decoded == .list(game: .pokemon, query: "Ascended", inProgress: false, groupingVersion: nil))
        #expect(decoded != .list(game: .pokemon, query: "Ascended", section: .all, options: .init()))

        let priorSort = Data(
            #"{"orderedList":{"game":"pokemon","query":"Ascended","section":"all_sets","sort":"owned_count_asc"}}"#.utf8
        )
        let decodedSort = try JSONDecoder().decode(TCGSets.Scope.self, from: priorSort)
        let legacyOrderedScope = TCGSets.Scope.orderedList(
            game: .pokemon,
            query: "Ascended",
            section: .allSets,
            sort: "owned_count_asc",
            options: nil
        )
        #expect(decodedSort == legacyOrderedScope)
        var options = ListOptions()
        options.sort = .init(field: CatalogSetListOptions.ownedCount, direction: .ascending)
        #expect(decodedSort != .list(game: .pokemon, query: "Ascended", section: .allSets, options: options))
    }

    @Test
    func `Loads one flat list for sorting and ownership and restores both sections when cleared`() async {
        let client = SetsModelTestClient(checklistContinuation: .succeed)
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = TCGSetsScreenModel(debounce: .zero)

        model.options.sort = .init(field: CatalogSetListOptions.ownedCount, direction: .ascending)
        let sorted = model.request(game: .pokemon, collectionRevision: 0)
        #expect(sorted.flatSection == .allSets)
        await model.search(sorted, using: sets)
        #expect(await client.listSections == [.allSets])
        #expect(await client.listSorts == ["owned_count_asc"])

        model.options.sort = .init(field: CatalogSetListOptions.ownedCount, direction: .descending)
        let reversed = model.request(game: .pokemon, collectionRevision: 0)
        await model.search(reversed, using: sets)
        #expect(await client.listSections == [.allSets, .allSets])
        #expect(await client.listSorts == ["owned_count_asc", "owned_count_desc"])

        model.options[CatalogSetListOptions.ownedOnly] = true
        let both = model.request(game: .pokemon, collectionRevision: 0)
        #expect(both.flatSection == .allSets)
        await model.search(both, using: sets)
        #expect(await client.listSections == [.allSets, .allSets, .allSets])
        #expect(await client.listSorts.last == "owned_count_desc")

        model.options.sort = nil
        model.query = "No match"
        let owned = model.request(game: .pokemon, collectionRevision: 0)
        #expect(owned.flatSection == .allSets)
        await model.search(owned, using: sets)
        #expect(await client.listSections == [.allSets, .allSets, .allSets, .allSets])
        #expect(model.showsEmptyState(for: .allSets, grouped: false))

        model.options[CatalogSetListOptions.ownedOnly] = false
        model.query = ""
        let grouped = model.request(game: .pokemon, collectionRevision: 0)
        #expect(grouped.flatSection == nil)
        await model.search(grouped, using: sets)
        let sections = await client.listSections
        #expect(await client.ownedOnlySelections.prefix(4) == [false, false, true, true])
        #expect(sections.count == 6)
        #expect(Set(sections.suffix(2)) == [.all, .inProgress])
        #expect(model.showsMySets)
        #expect(model.showsOtherSets)
    }

    @Test
    func `Discards an older continuation after switching to owned sets`() async throws {
        let client = SetsModelTestClient(checklistContinuation: .succeed)
        await client.pauseFlatContinuation()
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = TCGSetsScreenModel(debounce: .zero)
        model.options.sort = .init(field: CatalogSetListOptions.ownedCount, direction: .ascending)
        let sorted = model.request(game: .pokemon, collectionRevision: 0)
        await model.search(sorted, using: sets)
        try #require(model.nextScrollPage(.allSets, for: sorted)?.cursor == "more")

        async let continuation: Void = model.loadMore(.allSets, for: sorted, using: sets)
        await client.waitForFlatContinuation()
        model.options[CatalogSetListOptions.ownedOnly] = true
        let owned = model.request(game: .pokemon, collectionRevision: 0)
        await model.search(owned, using: sets)
        await client.completeFlatContinuation()
        await continuation

        #expect(model.nextScrollPage(.allSets, for: sorted) == nil)
        #expect(model.page(for: .allSets).entries.map(\.id) == ["me2pt5"])
        #expect(model.nextScrollPage(.allSets, for: owned)?.cursor == "progress-more")
    }

    @Test
    func `Keeps the first-load indicator through the request and a retry`() {
        var page = SetPageState<CatalogSetSummary>()
        #expect(page.showsInitialLoading)

        let request = page.begin()
        #expect(page.showsInitialLoading)

        let failure: SetPageState<CatalogSetSummary>.Read<CatalogSetPage<CatalogSetSummary>> = .failure(
            .service(.unavailable)
        )
        _ = page.finish(request, result: failure, replacing: true)
        #expect(!page.showsInitialLoading)
        #expect(page.failed)

        _ = page.begin()
        #expect(page.showsInitialLoading)
    }

    @Test
    func `Retries a failed continuation and keeps existing sets`() async {
        let client = SetsModelTestClient(checklistContinuation: .succeed)
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = TCGSetsScreenModel(debounce: .zero)
        model.query = "  Ascended  "
        let request = model.request(game: .pokemon, collectionRevision: 0)

        await model.search(request, using: sets)
        #expect(model.page(for: .all).entries.map(\.id) == ["me2pt5"])
        #expect(model.nextScrollPage(.all, for: request)?.cursor == "more")
        let inProgressPage = model.nextScrollPage(.inProgress, for: request)
        #expect(inProgressPage?.cursor == "progress-more")
        #expect(await client.lastQuery == "Ascended")

        await model.loadMore(.all, for: request, using: sets)
        let failed = model.page(for: .all)
        #expect(failed.failed)
        #expect(failed.nextCursor == "more")
        #expect(model.nextScrollPage(.all, for: request) == nil)
        #expect(failed.entries.map(\.id) == ["me2pt5"])
        #expect(model.nextScrollPage(.inProgress, for: request) == inProgressPage)
        await model.loadMore(.inProgress, for: request, using: sets)
        #expect(model.page(for: .inProgress).entries.map(\.id) == ["me2pt5", "me3"])
        #expect(model.page(for: .all).failed)

        await model.loadMore(.all, for: request, using: sets)
        let loaded = model.page(for: .all)
        #expect(!loaded.canLoadMore)
        #expect(loaded.entries.map(\.id) == ["me2pt5", "me3"])
    }

    @Test
    func `Changing checklist sort replaces its cursor and isolates cached pages`() async {
        let client = SetsModelTestClient(checklistContinuation: .succeed)
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = SetChecklistScreenModel(destination: destination, sets: sets, debounce: .zero)

        model.resultOrder = .priceDescending
        let price = model.request(collectionRevision: 0)
        await model.search(price)
        #expect(model.nextScrollPage(for: price)?.cursor == "more")

        model.resultOrder = .nameAscending
        let name = model.request(collectionRevision: 0)
        #expect(model.nextScrollPage(for: price) == nil)
        await model.search(name)
        await model.loadMore(for: name)
        #expect(await client.checklistSorts == [.priceDescending, .nameAscending, .nameAscending])
        #expect(await client.checklistContinuations == ["more"])

        model.resultOrder = .collectorNumberDescending
        let collector = model.request(collectionRevision: 0)
        #expect(collector.sort == .collectorNumberDescending)
        await model.search(collector)
        #expect(
            await client.checklistSorts == [
                .priceDescending,
                .nameAscending,
                .nameAscending,
                .collectorNumberDescending,
            ]
        )
    }

    @Test
    func `Checklist appends the next page and stops at the end`() async {
        let client = SetsModelTestClient(checklistContinuation: .succeed)
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = SetChecklistScreenModel(destination: destination, sets: sets, debounce: .zero)
        let request = model.request(collectionRevision: 0)

        await model.search(request)
        #expect(model.page.entries.map(\.printedNumber) == ["001"])
        #expect(model.nextScrollPage(for: request)?.cursor == "more")

        await model.loadMore(for: request)
        #expect(model.page.entries.map(\.printedNumber) == ["001", "002"])
        #expect(model.nextScrollPage(for: request) == nil)

        await model.loadMore(for: request)
        #expect(await client.checklistContinuations == ["more"])
    }

    @Test
    func `Checklist keeps sibling printings across pages and opens the selected printing`() async throws {
        let client = SetsModelTestClient(checklistContinuation: .succeed)
        let price = try #require(PreviewTCGPricingClient.samplePricedCards.first)
        await client.showSiblingPrintings(detail: price)
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = SetChecklistScreenModel(destination: destination, sets: sets, debounce: .zero)
        let request = model.request(collectionRevision: 0)

        await model.search(request)
        await model.loadMore(for: request)
        #expect(model.page.entries.map(\.number) == ["1", "1"])
        #expect(model.page.entries.map(\.id) == ["standard", "alternate"])
        #expect(model.page.entries.map(\.owned) == [true, false])
        let selected = try #require(model.page.entries.last)
        let detail = await sets.detail(for: selected, in: destination)
        #expect(await client.detailKeys == ["alternate"])
        #expect(detail?.card.id == price.id)
        #expect(detail?.variants.map(\.id) == [price.id])

        let standard = try #require(model.page.entries.first)
        let unavailable = await sets.detail(for: standard, in: destination)
        #expect(unavailable == nil)
    }

    @Test
    func `Checklist pauses automatic pagination until a failed page is retried`() async {
        let client = SetsModelTestClient(checklistContinuation: .failOnce)
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = SetChecklistScreenModel(destination: destination, sets: sets, debounce: .zero)
        let request = model.request(collectionRevision: 0)

        await model.search(request)
        await model.loadMore(for: request)
        #expect(model.page.entries.map(\.printedNumber) == ["001"])
        #expect(model.page.failed)
        #expect(model.nextScrollPage(for: request) == nil)

        await model.loadMore(for: request)
        #expect(model.page.entries.map(\.printedNumber) == ["001", "002"])
        #expect(!model.page.failed)
        #expect(await client.checklistContinuations == ["more", "more"])
    }

    @Test
    func `Discards the old checklist page after changing ownership filter`() async throws {
        let client = SetsModelTestClient(checklistContinuation: .pause)
        let holder = LogHolder(max: nil)
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: .temporaryDirectory,
            now: { .now },
            logger: KamaalLogger(from: TCGSets.self, holder: holder),
            preferences: nil
        )
        let model = SetChecklistScreenModel(destination: destination, sets: sets, debounce: .zero)
        let all = model.request(collectionRevision: 0)
        await model.search(all)
        let loading = Task { await model.loadMore(for: all) }
        await client.waitForChecklistContinuation()

        model.filter = .missing
        #expect(model.nextScrollPage(for: all) == nil)
        await model.search(model.request(collectionRevision: 0))
        await client.completeChecklistContinuation()
        await loading.value

        #expect(model.page.entries.map(\.number) == ["3"])
        #expect(model.summary?.progress.collected == 1)
        #expect(!model.page.isLoading)

        let logs = await holder.logs
        #expect(
            logs.map(\.message) == [
                "sets.page.started",
                "sets.page.applied",
                "sets.page.started",
                "sets.page.started",
                "sets.page.applied",
                "sets.page.cancelled",
            ]
        )
        let applied = try #require(logs.last { $0.message == "sets.page.applied" })
        #expect(applied.fields().contains(.init("filter", "missing", privacy: .public)))
        #expect(applied.fields().first { $0.name == "result_count" }?.value.displayText == "1")
        let cancelled = try #require(logs.last)
        #expect(cancelled.fields().contains(.init("filter", "all", privacy: .public)))
    }

    @Test
    func `Changes checklist order and rarity without applying an older continuation`() async {
        let client = SetsModelTestClient(checklistContinuation: .pause)
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = SetChecklistScreenModel(destination: destination, sets: sets, debounce: .zero)
        let ascending = model.request(collectionRevision: 0)
        await model.search(ascending)
        let oldPage = Task { await model.loadMore(for: ascending) }
        await client.waitForChecklistContinuation()

        model.order = .descending
        model.rarity = .init(labels: ["Rare"])
        let descending = model.request(collectionRevision: 0)
        await model.search(descending)
        await client.completeChecklistContinuation()
        await oldPage.value

        #expect(model.page.entries.map(\.number) == ["9"])
        #expect(model.availableRarities == ["Common", "Rare"])
        #expect(model.nextScrollPage(for: descending) == nil)
    }

    @Test
    func `Changing checklist illustrators isolates cached pages and discards a pending continuation`() async {
        let client = SetsModelTestClient(checklistContinuation: .pause)
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
        let model = SetChecklistScreenModel(destination: destination, sets: sets, debounce: .zero)
        let unfiltered = model.request(collectionRevision: 0)
        await model.search(unfiltered)
        let oldPage = Task { await model.loadMore(for: unfiltered) }
        await client.waitForChecklistContinuation()

        model.illustrators.labels = ["Ken Sugimori"]
        let filtered = model.request(collectionRevision: 0)
        #expect(model.nextScrollPage(for: unfiltered) == nil)
        await model.search(filtered)
        await client.completeChecklistContinuation()
        await oldPage.value

        #expect(model.page.entries.map(\.number) == ["8"])
        #expect(model.availableIllustrators == ["Ken Sugimori", "Mitsuhiro Arita"])
        #expect(model.nextScrollPage(for: filtered) == nil)

        model.illustrators.labels = []
        await model.search(unfiltered)
        #expect(model.page.entries.first?.number == "1")
        #expect(await client.checklistCalls == 3)
    }

    @Test
    func `Remembers the last collector number order across sets and relaunch`() throws {
        let suite = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let client = SetsModelTestClient(checklistContinuation: .succeed)
        let anotherSet = CatalogSetDestination(game: .onePiece, set: .init(id: "op01", name: "Romance Dawn"))
        let sets = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: preferences
        )
        let first = SetChecklistScreenModel(destination: destination, sets: sets, debounce: .zero)
        #expect(first.request(collectionRevision: 0).sort == .collectorNumberAscending)

        first.order = .descending
        let second = SetChecklistScreenModel(destination: anotherSet, sets: sets, debounce: .zero)
        #expect(second.request(collectionRevision: 0).sort == .collectorNumberDescending)
        let reopened = TCGSets(
            client: client,
            accountID: nil,
            cacheRoot: TCGSets.defaultCacheRoot,
            now: { .now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: preferences
        )
        let reopenedModel = SetChecklistScreenModel(destination: destination, sets: reopened, debounce: .zero)
        #expect(reopenedModel.request(collectionRevision: 0).sort == .collectorNumberDescending)

        second.order = .ascending
        #expect(first.request(collectionRevision: 0).sort == .collectorNumberAscending)
        preferences.set("unknown", forKey: "TCGSets.checklistOrder")
        #expect(
            TCGSets(
                client: client,
                accountID: nil,
                cacheRoot: TCGSets.defaultCacheRoot,
                now: { .now },
                logger: TCGLogging.logger(from: TCGSets.self),
                preferences: preferences
            ).checklistOrder == .ascending
        )
    }

    @Test
    func `Search discards an old continuation and clearing restores the unsearched cache`() async {
        let fixture = SetsCacheFixture(checklistContinuation: .pause)
        defer { fixture.cleanUp() }
        let model = fixture.makeChecklist(sets: fixture.makeSets())
        model.filter = .all
        let unsearched = model.request(collectionRevision: 0)
        await model.search(unsearched)
        let oldPage = Task { await model.loadMore(for: unsearched) }
        await fixture.client.waitForChecklistContinuation()

        model.query = " 9 "
        #expect(model.nextScrollPage(for: unsearched) == nil)
        await model.search(model.request(collectionRevision: 0))
        await fixture.client.completeChecklistContinuation()
        await oldPage.value
        #expect(model.page.entries.map(\.number) == ["9"])

        model.query = "8"
        await model.search(model.request(collectionRevision: 0))
        #expect(model.page.entries.map(\.number) == ["8"])

        model.query = " "
        await model.search(model.request(collectionRevision: 0))
        #expect(model.page.entries.map(\.number).first == "1")
        #expect(await fixture.client.checklistQueries == [nil, nil, "9", "8"])
    }

    @Test
    func `Restores paginated sets and checklists after relaunch and refetches at 24 hours`() async {
        let fixture = SetsCacheFixture()
        defer { fixture.cleanUp() }
        await fixture.client.setContinuationFailures([])
        await fixture.client.hideInProgressResults()
        let sets = fixture.makeSets()
        let list = fixture.makeList()
        let request = fixture.listRequest(list)
        await list.search(request, using: sets)
        await list.loadMore(.all, for: request, using: sets)
        let checklist = fixture.makeChecklist(sets: sets)
        checklist.filter = .all
        let initialChecklistRequest = checklist.request(collectionRevision: 0)
        await checklist.search(initialChecklistRequest)
        await checklist.loadMore(for: initialChecklistRequest)
        #expect(await fixture.client.listCalls == 3)
        #expect(await fixture.client.checklistCalls == 2)

        fixture.now += 23 * 3_600
        let holder = LogHolder(max: nil)
        let reopened = fixture.makeSets(logger: KamaalLogger(from: TCGSets.self, holder: holder))
        let reopenedList = fixture.makeList()
        let reopenedRequest = fixture.listRequest(reopenedList)
        await reopenedList.search(reopenedRequest, using: reopened)
        #expect(reopenedList.page(for: .inProgress).hasLoaded)
        #expect(reopenedList.page(for: .inProgress).entries.isEmpty)
        #expect(reopenedList.nextScrollPage(.all, for: reopenedRequest)?.cursor == "more")
        await reopenedList.loadMore(.all, for: reopenedRequest, using: reopened)
        let reopenedChecklist = fixture.makeChecklist(sets: reopened)
        reopenedChecklist.filter = .all
        let checklistRequest = reopenedChecklist.request(collectionRevision: 0)
        await reopenedChecklist.search(checklistRequest)
        #expect(reopenedChecklist.nextScrollPage(for: checklistRequest)?.cursor == "more")
        await reopenedChecklist.loadMore(for: checklistRequest)
        #expect(reopenedList.page(for: .all).entries.map(\.id) == ["me2pt5", "me3"])
        #expect(reopenedChecklist.page.entries.map(\.number) == ["1", "2"])
        #expect(await fixture.client.listCalls == 3)
        #expect(await fixture.client.checklistCalls == 2)
        let restored = await holder.logs.filter { $0.message == "sets.page.applied" }
        #expect(restored.count == 5)
        #expect(restored.allSatisfy { $0.fields().contains(.init("source", "cache", privacy: .public)) })

        fixture.now += 3_600
        await reopenedList.search(reopenedRequest, using: reopened)
        await reopenedChecklist.search(checklistRequest)
        #expect(reopenedList.page(for: .all).entries.map(\.id) == ["me2pt5", "me3"])
        #expect(reopenedChecklist.page.entries.map(\.number) == ["1", "2"])
        #expect(await fixture.client.listCalls == 6)
        #expect(await fixture.client.checklistCalls == 4)
    }

    @Test
    func `Loads cached checklist pages offline and refreshes missing illustrator choices when online`() async {
        let fixture = SetsCacheFixture()
        defer { fixture.cleanUp() }
        await fixture.client.setChecklistIllustrators(nil, firstPageFailure: nil)

        let original = fixture.makeChecklist(sets: fixture.makeSets())
        original.filter = .all
        let request = original.request(collectionRevision: 0)
        await original.search(request)
        await original.loadMore(for: request)
        #expect(original.page.entries.map(\.number) == ["1", "2"])
        #expect(await fixture.client.checklistCalls == 2)

        await fixture.client.setChecklistIllustrators(nil, firstPageFailure: .unavailable)
        let reopened = fixture.makeChecklist(sets: fixture.makeSets())
        reopened.filter = .all
        await reopened.search(request)
        #expect(reopened.page.firstPageID == original.page.firstPageID)
        #expect(!reopened.page.failed)
        #expect(reopened.nextScrollPage(for: request)?.cursor == "more")
        await reopened.loadMore(for: request)
        #expect(reopened.page.entries.map(\.number) == ["1", "2"])
        #expect(await fixture.client.checklistCalls == 3)

        await fixture.client.setChecklistIllustrators(["Ken Sugimori"], firstPageFailure: nil)
        await reopened.search(request)
        #expect(reopened.availableIllustrators == ["Ken Sugimori"])
        #expect(reopened.page.entries.map(\.number) == ["1", "2"])
        #expect(await fixture.client.checklistCalls == 5)

        let later = fixture.makeChecklist(sets: fixture.makeSets())
        later.filter = .all
        await later.search(request)
        await later.loadMore(for: request)
        #expect(later.availableIllustrators == ["Ken Sugimori"])
        #expect(later.page.entries.map(\.number) == ["1", "2"])
        #expect(await fixture.client.checklistCalls == 5)
    }

    @Test
    func `Pull to refresh replaces both loaded pages and retains them on revisit`() async {
        let fixture = SetsCacheFixture()
        defer { fixture.cleanUp() }
        await fixture.client.setContinuationFailures([])
        let sets = fixture.makeSets()
        let list = fixture.makeList()
        let request = fixture.listRequest(list)
        await list.search(request, using: sets)
        await list.loadMore(.all, for: request, using: sets)
        await list.search(request, using: sets)
        #expect(list.page(for: .all).entries.map(\.id) == ["me2pt5", "me3"])
        #expect(await fixture.client.listCalls == 3)

        await list.refresh(request, using: sets)
        #expect(list.page(for: .all).entries.map(\.id) == ["me2pt5", "me3"])
        #expect(await fixture.client.listCalls == 6)
        await list.search(request, using: sets)
        #expect(await fixture.client.listCalls == 6)
    }

    @Test
    func `Refreshes a first page after the server rejects a saved cursor`() async {
        let fixture = SetsCacheFixture()
        defer { fixture.cleanUp() }
        await fixture.client.setContinuationFailures([.invalidRequest([])])
        let sets = fixture.makeSets()
        let list = fixture.makeList()
        let request = fixture.listRequest(list)
        await list.search(request, using: sets)
        await list.loadMore(.all, for: request, using: sets)
        #expect(list.page(for: .all).failed)
        #expect(list.page(for: .all).entries.map(\.id) == ["me2pt5"])
        #expect(list.page(for: .all).nextCursor == nil)

        await list.loadMore(.all, for: request, using: sets)
        #expect(!list.page(for: .all).failed)
        #expect(list.page(for: .all).nextCursor == "more")
        #expect(await fixture.client.listCalls == 4)
    }

    @Test
    func `Isolates account caches and persists collection edit invalidation`() async {
        let fixture = SetsCacheFixture()
        defer { fixture.cleanUp() }
        let sets = fixture.makeSets()
        let alice = fixture.makeList()
        await alice.search(fixture.listRequest(alice), using: sets)

        fixture.account = "bob@example.com"
        let bob = fixture.makeList()
        await bob.search(fixture.listRequest(bob), using: sets)
        #expect(await fixture.client.listCalls == 4)

        fixture.account = "alice@example.com"
        let aliceAgain = fixture.makeList()
        await aliceAgain.search(fixture.listRequest(aliceAgain), using: sets)
        #expect(await fixture.client.listCalls == 4)

        sets.updateCollectionRevision(1)
        let reopened = fixture.makeSets()
        let afterEdit = fixture.makeList()
        await afterEdit.search(fixture.listRequest(afterEdit), using: reopened)
        #expect(await fixture.client.listCalls == 6)
    }

    @Test
    func `Discards an in flight checklist continuation when the account changes`() async {
        let fixture = SetsCacheFixture(checklistContinuation: .pause)
        defer { fixture.cleanUp() }
        let sets = fixture.makeSets()
        let checklist = fixture.makeChecklist(sets: sets)
        checklist.filter = .all
        let request = checklist.request(collectionRevision: 0)
        await checklist.search(request)
        let loading = Task { await checklist.loadMore(for: request) }
        await fixture.client.waitForChecklistContinuation()

        fixture.account = "bob@example.com"
        sets.updateAccount()
        await fixture.client.completeChecklistContinuation()
        await loading.value
        #expect(checklist.page.entries.map(\.number) == ["1"])

        let other = fixture.makeChecklist(sets: sets)
        await other.search(other.request(collectionRevision: 0))
        #expect(other.page.entries.map(\.number) == ["3"])
        #expect(await fixture.client.checklistCalls == 3)
    }
}

@MainActor
private final class SetsCacheFixture {
    let client: SetsModelTestClient
    var account: String? = "alice@example.com"
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    convenience init() { self.init(checklistContinuation: .succeed) }

    init(checklistContinuation: SetsModelTestClient.ChecklistContinuation) {
        client = SetsModelTestClient(checklistContinuation: checklistContinuation)
    }

    func makeSets() -> TCGSets {
        TCGSets(
            client: client,
            accountID: { self.account },
            cacheRoot: root,
            now: { self.now },
            logger: TCGLogging.logger(from: TCGSets.self),
            preferences: nil
        )
    }

    func makeSets(logger: KamaalLogger) -> TCGSets {
        TCGSets(
            client: client,
            accountID: { self.account },
            cacheRoot: root,
            now: { self.now },
            logger: logger,
            preferences: nil
        )
    }

    func makeList() -> TCGSetsScreenModel {
        let model = TCGSetsScreenModel(debounce: .zero)
        model.query = "  Ascended  "
        return model
    }

    func listRequest(_ model: TCGSetsScreenModel) -> TCGSetsScreenModel.Request {
        model.request(game: .pokemon, collectionRevision: 0)
    }

    func makeChecklist(sets: TCGSets) -> SetChecklistScreenModel {
        let destination = CatalogSetDestination(game: .pokemon, set: .init(id: "me2pt5", name: "Ascended Heroes"))
        let model = SetChecklistScreenModel(destination: destination, sets: sets, debounce: .zero)
        model.filter = .missing
        return model
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

private actor SetsModelTestClient: TCGSetsClient {
    enum ChecklistContinuation {
        case succeed, failOnce, pause
    }

    private var continuationFailures: [CatalogSetsError] = [.unavailable]
    private var showsInProgress = true
    private let checklistContinuation: ChecklistContinuation
    private var pausesFlatContinuation = false
    private var checklistResponse: CheckedContinuation<Void, Never>?
    private var checklistRequested: CheckedContinuation<Void, Never>?
    private var flatResponse: CheckedContinuation<Void, Never>?
    private var flatRequested: CheckedContinuation<Void, Never>?
    private(set) var checklistContinuations: [String] = []
    private(set) var checklistQueries: [String?] = []
    private(set) var checklistSorts: [CardListSort] = []
    private(set) var lastQuery: String?
    private(set) var listCalls = 0
    private(set) var listSections: [CatalogSetListSection] = []
    private(set) var listSorts: [String?] = []
    private(set) var ownedOnlySelections: [Bool] = []
    private(set) var checklistCalls = 0
    private var checklistIllustrators: Set<String>? = ["Ken Sugimori", "Mitsuhiro Arita"]
    private var checklistFirstPageFailure: CatalogSetsError?
    private(set) var detailKeys: [String?] = []
    private var alternateDetail: PricedCard?

    func showSiblingPrintings(detail: PricedCard) {
        alternateDetail = detail
    }

    func setContinuationFailures(_ errors: [CatalogSetsError]) {
        continuationFailures = errors
    }

    func hideInProgressResults() { showsInProgress = false }

    func setChecklistIllustrators(_ names: Set<String>?, firstPageFailure: CatalogSetsError?) {
        checklistIllustrators = names
        checklistFirstPageFailure = firstPageFailure
    }

    init(checklistContinuation: ChecklistContinuation) {
        self.checklistContinuation = checklistContinuation
    }

    func list(
        game: ClientCardGame,
        query: String?,
        section: CatalogSetListSection,
        options: ListOptions,
        cursor: String?
    ) async -> Result<CatalogSetPage<CatalogSetSummary>, CatalogSetsError> {
        listCalls += 1
        listSections.append(section)
        listSorts.append(options.sort?.wireValue)
        let ownedOnly = options[CatalogSetListOptions.ownedOnly]
        ownedOnlySelections.append(ownedOnly)
        lastQuery = query
        let inProgress = section == .inProgress || ownedOnly
        if query == "No match" || (query == "My match" && !inProgress) {
            return .success(.init(entries: [], nextCursor: nil))
        }
        let ascended = summary(id: "me2pt5", name: "Ascended Heroes", collected: 1)
        if inProgress {
            if !showsInProgress { return .success(.init(entries: [], nextCursor: nil)) }
            if cursor == nil { return .success(.init(entries: [ascended], nextCursor: "progress-more")) }
            let perfectOrder = summary(id: "me3", name: "Perfect Order", collected: 1)
            return .success(.init(entries: [perfectOrder], nextCursor: nil))
        }
        guard cursor != nil else { return .success(.init(entries: [ascended], nextCursor: "more")) }

        if section == .allSets, pausesFlatContinuation {
            await withCheckedContinuation { continuation in
                flatResponse = continuation
                flatRequested?.resume()
                flatRequested = nil
            }
            return .success(.init(entries: [summary(id: "me3", name: "Perfect Order", collected: 0)], nextCursor: nil))
        }
        if !continuationFailures.isEmpty { return .failure(continuationFailures.removeFirst()) }
        let perfectOrder = summary(id: "me3", name: "Perfect Order", collected: 0)
        return .success(.init(entries: [ascended, perfectOrder], nextCursor: nil))
    }

    func pauseFlatContinuation() { pausesFlatContinuation = true }

    func waitForFlatContinuation() async {
        guard flatResponse == nil else { return }
        await withCheckedContinuation { flatRequested = $0 }
    }

    func completeFlatContinuation() {
        flatResponse?.resume()
        flatResponse = nil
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
        checklistCalls += 1
        checklistQueries.append(query)
        checklistSorts.append(sort)
        if cursor == nil, let checklistFirstPageFailure { return .failure(checklistFirstPageFailure) }
        if alternateDetail != nil {
            let firstPage = cursor == nil
            let card = CatalogSetCard(
                number: "1",
                printedNumber: "001",
                name: "Card",
                imageURL: nil,
                owned: firstPage,
                printing: .init(key: firstPage ? "standard" : "alternate", variantName: nil, variantIndex: nil)
            )
            return .success(
                .init(
                    availableRarities: nil,
                    availableIllustrators: nil,
                    cards: .init(entries: [card], nextCursor: firstPage ? "more" : nil),
                    set: summary(id: setID, name: "Ascended Heroes", collected: 1)
                )
            )
        }
        let isAll = filter == .all
        if let cursor {
            checklistContinuations.append(cursor)
            if checklistContinuation == .failOnce && checklistContinuations.count == 1 {
                return .failure(.unavailable)
            }
            if checklistContinuation == .pause {
                await withCheckedContinuation { continuation in
                    checklistResponse = continuation
                    checklistRequested?.resume()
                    checklistRequested = nil
                }
            }
        }
        let number: String
        if let query {
            number = query
        } else if illustrators.labels == ["Ken Sugimori"] {
            number = "8"
        } else if sort == .collectorNumberDescending && rarity.labels == ["Rare"] {
            number = "9"
        } else if !isAll {
            number = "3"
        } else {
            number = cursor == nil ? "1" : "2"
        }
        let card = CatalogSetCard(
            number: number,
            printedNumber: "00\(number)",
            name: "Card",
            imageURL: nil,
            owned: isAll,
            printing: nil
        )
        return .success(
            .init(
                availableRarities: ["Common", "Rare"],
                availableIllustrators: cursor == nil ? checklistIllustrators : nil,
                cards: .init(
                    entries: [card],
                    nextCursor: query == nil && isAll && cursor == nil && sort != .collectorNumberDescending
                        && illustrators.labels.isEmpty
                        ? "more" : nil
                ),
                set: summary(id: setID, name: "Ascended Heroes", collected: isAll ? 0 : 1)
            )
        )
    }

    func detail(
        game: ClientCardGame,
        setID: String,
        number: String,
        printingKey: String?
    ) async -> Result<[PricedCard], CatalogSetsError> {
        detailKeys.append(printingKey)
        guard printingKey == "alternate", let alternateDetail else { return .success([]) }
        return .success([alternateDetail])
    }

    func waitForChecklistContinuation() async {
        guard checklistResponse == nil else { return }
        await withCheckedContinuation { checklistRequested = $0 }
    }

    func completeChecklistContinuation() {
        checklistResponse?.resume()
        checklistResponse = nil
    }

    private func summary(id: String, name: String, collected: Int) -> CatalogSetSummary {
        .init(
            set: .init(id: id, name: name),
            logo: nil,
            symbol: nil,
            language: "en",
            releaseDate: nil,
            progress: .init(collected: collected, total: 10)
        )
    }
}
