import Foundation
import KamaalLogger
import Testing

@testable import TCGClient
@testable import TCGSets

@MainActor
struct TCGSetsScreenModelTests {
    private let destination = CatalogSetDestination(game: .pokemon, set: .init(id: "me2pt5", name: "Ascended Heroes"))

    @Test
    func `Retries a failed continuation and keeps existing sets`() async {
        let client = SetsModelTestClient(checklistContinuation: .succeed)
        let sets = TCGSets(client: client)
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
    func `Checklist appends the next page and stops at the end`() async {
        let client = SetsModelTestClient(checklistContinuation: .succeed)
        let sets = TCGSets(client: client)
        let model = SetChecklistScreenModel(destination: destination)
        let request = model.request(collectionRevision: 0)

        await model.search(request, using: sets)
        #expect(model.page.entries.map(\.printedNumber) == ["001"])
        #expect(model.nextScrollPage(for: request)?.cursor == "more")

        await model.loadMore(for: request, using: sets)
        #expect(model.page.entries.map(\.printedNumber) == ["001", "002"])
        #expect(model.nextScrollPage(for: request) == nil)

        await model.loadMore(for: request, using: sets)
        #expect(await client.checklistContinuations == ["more"])
    }

    @Test
    func `Checklist pauses automatic pagination until a failed page is retried`() async {
        let client = SetsModelTestClient(checklistContinuation: .failOnce)
        let sets = TCGSets(client: client)
        let model = SetChecklistScreenModel(destination: destination)
        let request = model.request(collectionRevision: 0)

        await model.search(request, using: sets)
        await model.loadMore(for: request, using: sets)
        #expect(model.page.entries.map(\.printedNumber) == ["001"])
        #expect(model.page.failed)
        #expect(model.nextScrollPage(for: request) == nil)

        await model.loadMore(for: request, using: sets)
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
            logger: KamaalLogger(from: TCGSets.self, holder: holder)
        )
        let model = SetChecklistScreenModel(destination: destination)
        let all = model.request(collectionRevision: 0)
        await model.search(all, using: sets)
        let loading = Task { await model.loadMore(for: all, using: sets) }
        await client.waitForChecklistContinuation()

        model.filter = .missing
        #expect(model.nextScrollPage(for: all) == nil)
        await model.search(model.request(collectionRevision: 0), using: sets)
        await client.completeChecklistContinuation()
        await loading.value

        #expect(model.page.entries.map(\.number) == ["3"])
        #expect(model.summary?.progress.collected == 1)
        #expect(!model.page.isLoading)

        let logs = await holder.logs
        #expect(
            logs.map(\.message) == [
                "sets.page.started", "sets.page.applied", "sets.page.started", "sets.page.started",
                "sets.page.applied", "sets.page.cancelled",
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
        let sets = TCGSets(client: client)
        let model = SetChecklistScreenModel(destination: destination)
        let ascending = model.request(collectionRevision: 0)
        await model.search(ascending, using: sets)
        let oldPage = Task { await model.loadMore(for: ascending, using: sets) }
        await client.waitForChecklistContinuation()

        model.order = .descending
        model.rarity = .init(labels: ["Rare"])
        let descending = model.request(collectionRevision: 0)
        await model.search(descending, using: sets)
        await client.completeChecklistContinuation()
        await oldPage.value

        #expect(model.page.entries.map(\.number) == ["9"])
        #expect(model.availableRarities == ["Common", "Rare"])
        #expect(model.nextScrollPage(for: descending) == nil)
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
        let checklist = fixture.makeChecklist()
        checklist.filter = .all
        let initialChecklistRequest = checklist.request(collectionRevision: 0)
        await checklist.search(initialChecklistRequest, using: sets)
        await checklist.loadMore(for: initialChecklistRequest, using: sets)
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
        let reopenedChecklist = fixture.makeChecklist()
        reopenedChecklist.filter = .all
        let checklistRequest = reopenedChecklist.request(collectionRevision: 0)
        await reopenedChecklist.search(checklistRequest, using: reopened)
        #expect(reopenedChecklist.nextScrollPage(for: checklistRequest)?.cursor == "more")
        await reopenedChecklist.loadMore(for: checklistRequest, using: reopened)
        #expect(reopenedList.page(for: .all).entries.map(\.id) == ["me2pt5", "me3"])
        #expect(reopenedChecklist.page.entries.map(\.number) == ["1", "2"])
        #expect(await fixture.client.listCalls == 3)
        #expect(await fixture.client.checklistCalls == 2)
        let restored = await holder.logs.filter { $0.message == "sets.page.applied" }
        #expect(restored.count == 5)
        #expect(restored.allSatisfy { $0.fields().contains(.init("source", "cache", privacy: .public)) })

        fixture.now += 3_600
        await reopenedList.search(reopenedRequest, using: reopened)
        await reopenedChecklist.search(checklistRequest, using: reopened)
        #expect(await fixture.client.listCalls == 5)
        #expect(await fixture.client.checklistCalls == 3)
    }

    @Test
    func `Pull to refresh discards cached continuations and preserves the new first page on revisit`() async {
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
        #expect(list.page(for: .all).entries.map(\.id) == ["me2pt5"])
        #expect(await fixture.client.listCalls == 5)
        await list.loadMore(.all, for: request, using: sets)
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
        let checklist = fixture.makeChecklist()
        checklist.filter = .all
        let request = checklist.request(collectionRevision: 0)
        await checklist.search(request, using: sets)
        let loading = Task { await checklist.loadMore(for: request, using: sets) }
        await fixture.client.waitForChecklistContinuation()

        fixture.account = "bob@example.com"
        sets.updateAccount()
        await fixture.client.completeChecklistContinuation()
        await loading.value
        #expect(checklist.page.entries.map(\.number) == ["1"])

        let other = fixture.makeChecklist()
        await other.search(other.request(collectionRevision: 0), using: sets)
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
        TCGSets(client: client, accountID: { self.account }, cacheRoot: root, now: { self.now })
    }

    func makeSets(logger: KamaalLogger) -> TCGSets {
        TCGSets(client: client, accountID: { self.account }, cacheRoot: root, now: { self.now }, logger: logger)
    }

    func makeList() -> TCGSetsScreenModel {
        let model = TCGSetsScreenModel(debounce: .zero)
        model.query = "  Ascended  "
        return model
    }

    func listRequest(_ model: TCGSetsScreenModel) -> TCGSetsScreenModel.Request {
        model.request(game: .pokemon, collectionRevision: 0)
    }

    func makeChecklist() -> SetChecklistScreenModel {
        let destination = CatalogSetDestination(game: .pokemon, set: .init(id: "me2pt5", name: "Ascended Heroes"))
        let model = SetChecklistScreenModel(destination: destination)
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
    private var checklistResponse: CheckedContinuation<Void, Never>?
    private var checklistRequested: CheckedContinuation<Void, Never>?
    private(set) var checklistContinuations: [String] = []
    private(set) var lastQuery: String?
    private(set) var listCalls = 0
    private(set) var checklistCalls = 0

    func setContinuationFailures(_ errors: [CatalogSetsError]) {
        continuationFailures = errors
    }

    func hideInProgressResults() { showsInProgress = false }

    init(checklistContinuation: ChecklistContinuation) {
        self.checklistContinuation = checklistContinuation
    }

    func list(
        game: ClientCardGame,
        query: String?,
        inProgress: Bool,
        cursor: String?
    ) async -> Result<CatalogSetPage<CatalogSetSummary>, CatalogSetsError> {
        listCalls += 1
        lastQuery = query
        let ascended = summary(id: "me2pt5", name: "Ascended Heroes", collected: 1)
        if inProgress {
            if !showsInProgress { return .success(.init(entries: [], nextCursor: nil)) }
            if cursor == nil { return .success(.init(entries: [ascended], nextCursor: "progress-more")) }
            let perfectOrder = summary(id: "me3", name: "Perfect Order", collected: 1)
            return .success(.init(entries: [perfectOrder], nextCursor: nil))
        }
        guard cursor != nil else { return .success(.init(entries: [ascended], nextCursor: "more")) }

        if !continuationFailures.isEmpty { return .failure(continuationFailures.removeFirst()) }
        let perfectOrder = summary(id: "me3", name: "Perfect Order", collected: 0)
        return .success(.init(entries: [ascended, perfectOrder], nextCursor: nil))
    }

    func checklist(
        game: ClientCardGame,
        setID: String,
        filter: CatalogChecklistFilter,
        order: CatalogChecklistOrder,
        rarity: CardFilterSelection,
        cursor: String?
    ) async -> Result<CatalogChecklistPage, CatalogSetsError> {
        checklistCalls += 1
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
        if order == .descending && rarity.labels == ["Rare"] {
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
            owned: isAll
        )
        return .success(
            .init(
                availableRarities: ["Common", "Rare"],
                cards: .init(entries: [card], nextCursor: isAll && cursor == nil && order == .ascending ? "more" : nil),
                set: summary(id: setID, name: "Ascended Heroes", collected: isAll ? 0 : 1)
            )
        )
    }

    func detail(
        game: ClientCardGame,
        setID: String,
        number: String
    ) async -> Result<[PricedCard], CatalogSetsError> {
        .failure(.unavailable)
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
            progress: .init(collected: collected, total: 10)
        )
    }
}
