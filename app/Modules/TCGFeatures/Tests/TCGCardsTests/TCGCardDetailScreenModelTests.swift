import Foundation
import HTTPTypes
import KamaalAuth
import OpenAPIRuntime
import TCGUtils
import Testing

@testable import TCGCards
@testable import TCGClient

@Suite("Collection Detail Screen Model Tests")
@MainActor
struct TCGCardDetailScreenModelTests {
    @Test
    func `Refreshing display prices preserves an open editor draft`() throws {
        let model = makeModel()
        model.edit()
        let editor = try #require(model.editor)
        editor.values.notes = "Unsaved draft"
        let refreshed = CardWithPrice(
            card: model.card.card,
            price: .init(cardId: model.card.card.id, status: .noPrice, price: nil, valuation: nil),
            imageURL: nil,
            contentHash: nil,
            searchIdentifiers: nil
        )
        model.replaceDisplay(with: refreshed)
        #expect(model.card == refreshed)
        #expect(model.editor === editor)
        #expect(editor.values.notes == "Unsaved draft")
        #expect(editor.hasUnsavedChanges)
    }

    @Test
    func `Editing ownership keeps the card in its catalog set and filtered list`() async throws {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        try await feature.load(
            filters: .init(
                game: .pokemon,
                setNames: ["Base Set"],
                illustrators: [],
                query: nil,
                rarity: nil,
                sort: nil,
                tagID: nil,
                languages: []
            )
        )
        .get()
        let model = TCGCardDetailScreenModel(card: try #require(feature.cards.first))
        model.edit()
        let editor = try #require(model.editor)
        editor.values.notes = "For trade"

        await model.save(using: feature)

        #expect(model.editor == nil)
        #expect(model.card.card.setName == "Base Set")
        #expect(model.card.card.notes == "For trade")
        #expect(feature.cards.first?.card == model.card.card)
    }

    @Test
    func `Details start read only and edit prefills every value`() throws {
        let model = makeModel()
        #expect(model.editor == nil)
        model.edit()
        let editor = try #require(model.editor)
        #expect(editor.values == CardFormValues(card: model.card.card))
        #expect(!editor.hasUnsavedChanges)
        #expect(editor.requestDismissal())
        editor.values.notes = "Draft"
        model.edit()
        #expect(model.editor === editor)
        #expect(editor.values.notes == "Draft")
    }

    @Test
    func `Saving returns to updated details and resets the next edit baseline`() async throws {
        let feature = TCGCards(
            client: .preview(cardsOutcome: .success(cards: PreviewTCGCardsClient.sampleCards)),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        try await feature.load(filters: .unfiltered)
            .get()
        let model = TCGCardDetailScreenModel(card: try #require(feature.cards.first))
        model.edit()
        let editor = try #require(model.editor)
        let originalName = editor.values.name
        editor.values.notes = "  Saved note  "
        editor.values.quantities = [.nearMint: 3]
        await model.save(using: feature)
        #expect(model.editor == nil)
        #expect(model.card == feature.cards.first)
        #expect(model.card.card.name == originalName)
        #expect(model.card.card.notes == "Saved note")
        #expect(model.card.card.quantities == [.init(condition: .nearMint, quantity: 3)])
        model.edit()
        let nextEditor = try #require(model.editor)
        #expect(nextEditor.values.name == originalName)
        #expect(nextEditor.values.notes == "Saved note")
        #expect(!nextEditor.hasUnsavedChanges)
        #expect(nextEditor.requestDismissal())
    }

    @Test
    func `Invalid save keeps the draft and existing details`() async throws {
        let model = makeModel()
        let original = model.card
        model.edit()
        let editor = try #require(model.editor)
        editor.values.batches = []
        await model.save(
            using: TCGCards(
                client: .preview(cardsOutcome: .empty),
                snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                now: { .now },
                logger: TCGLogging.logger(from: TCGCards.self)
            )
        )
        #expect(model.editor === editor)
        #expect(editor.values.batches.isEmpty)
        #expect(editor.fieldErrors[.quantities] != nil)
        #expect(model.card == original)
        #expect(!editor.requestDismissal())
        #expect(editor.isShowingDiscardConfirmation)
        editor.keepEditing()
        #expect(!editor.isShowingDiscardConfirmation)
    }

    @Test
    func `Failed save keeps edits and error feedback`() async throws {
        let model = makeModel()
        let original = model.card
        model.edit()
        let editor = try #require(model.editor)
        editor.values.notes = "Draft"
        await model.save(
            using: TCGCards(
                client: .preview(cardsOutcome: .serverUnavailable),
                snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
                now: { .now },
                logger: TCGLogging.logger(from: TCGCards.self)
            )
        )
        #expect(model.editor === editor)
        #expect(editor.values.notes == "Draft")
        #expect(editor.toast != nil)
        #expect(model.card == original)
    }

    @Test
    func `Repeated save and dismissal are blocked while submission is pending`() async throws {
        let transport = PendingDetailSaveTransport()
        let credentials = Credentials(
            authToken: "auth-token",
            authTokenExpiryDate: .distantFuture,
            sessionToken: "session-token",
            sessionUpdateAge: 1800,
            lastSessionUpdate: .distantPast
        )
        let client = TCGClient.default(
            transport: transport,
            credentialsKeychainKey: "detail-save-test",
            credentialsStore: InMemoryCredentialsStore(seed: try JSONEncoder().encode(credentials))
        )
        let feature = TCGCards(
            client: client,
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        let model = makeModel()
        model.edit()
        let editor = try #require(model.editor)
        editor.values.notes = "Draft"
        let submission = Task { await model.save(using: feature) }
        await transport.waitForRequest()
        #expect(editor.isSubmitting)
        #expect(!editor.requestDismissal())
        await model.save(using: feature)
        #expect(await transport.requestCount == 1)
        await transport.failRequest()
        await submission.value
        #expect(model.editor === editor)
        #expect(!editor.isSubmitting)
        #expect(editor.values.notes == "Draft")
    }

    @Test
    func `Owned artwork takes precedence and legacy downloads recover their image URL`() throws {
        let original = makeModel().card
        let previousURL = try #require(original.imageURL)
        let currentURL = try #require(URL(string: "https://example.com/current-card.png"))
        let current = CardWithPrice(
            card: original.card,
            price: original.price,
            imageURL: currentURL,
            contentHash: nil,
            searchIdentifiers: nil
        )
        let data = try JSONEncoder().encode(current)
        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "artworkURL")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)

        #expect(try JSONDecoder().decode(CardWithPrice.self, from: data).imageURL == currentURL)
        #expect(try JSONDecoder().decode(CardWithPrice.self, from: legacyData).imageURL == previousURL)
    }

    @Test
    func `Image exploration preserves collection details`() throws {
        let model = TCGCardsListScreenModel(preferences: nil)
        let card = makeModel().card
        model.showDetails(of: card)
        model.exploreImage(of: card)
        #expect(model.presentedImageURL == card.imageURL)
        model.presentedImageURL = nil
        let route = try #require(model.presentedForm)
        #expect(route.id == .detail(card.card.id))
    }

    @Test
    func `Missing artwork does not open image exploration`() {
        let model = TCGCardsListScreenModel(preferences: nil)
        let card = PreviewTCGCardsClient.sampleCards[0]
        model.exploreImage(
            of: .init(
                card: card,
                price: .init(cardId: card.id, status: .noMatch, price: nil, valuation: nil),
                imageURL: nil,
                contentHash: nil,
                searchIdentifiers: nil
            )
        )
        #expect(model.presentedImageURL == nil)
        #expect(model.presentedForm == nil)
    }

    private func makeModel() -> TCGCardDetailScreenModel {
        let card = PreviewTCGCardsClient.sampleCards[0]
        return .init(
            card: .init(
                card: card,
                price: PreviewTCGCardsClient.price(for: card),
                imageURL: nil,
                contentHash: nil,
                searchIdentifiers: nil
            )
        )
    }
}

private actor PendingDetailSaveTransport: ClientTransport {
    private(set) var requestCount = 0
    private var waitingForRequest: CheckedContinuation<Void, Never>?
    private var response: CheckedContinuation<(HTTPResponse, HTTPBody?), Never>?

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (
        HTTPResponse, HTTPBody?
    ) {
        requestCount += 1
        return await withCheckedContinuation { continuation in
            response = continuation
            waitingForRequest?.resume()
            waitingForRequest = nil
        }
    }

    func waitForRequest() async {
        guard requestCount == 0 else { return }
        await withCheckedContinuation { waitingForRequest = $0 }
    }

    func failRequest() {
        guard let response else { preconditionFailure("A detail save must be pending.") }
        self.response = nil
        response.resume(returning: (HTTPResponse(status: .serviceUnavailable), nil))
    }
}
