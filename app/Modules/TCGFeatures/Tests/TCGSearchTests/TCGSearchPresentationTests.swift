import Foundation
import SwiftUI
import TCGListSupport
import TCGUtils
import Testing

@testable import TCGCardDetails
@testable import TCGClient
@testable import TCGSearch

@Suite("Search Presentation Tests")
@MainActor
struct TCGSearchPresentationTests {
    @Test
    func `Pokémon variants share a picker and Add retains the selected printing`() throws {
        let holofoil = SearchVariantFixtures.pokemon("swsh8a_ja-12", group: "swsh8a_ja-12", name: "holofoil")
        let reverse = SearchVariantFixtures.pokemon("xerneas-reverse", group: "swsh8a_ja-12", name: "reverseHolofoil")
        let other = SearchVariantFixtures.pokemon("other-set-12", group: "other-set-12", name: "normal")
        let groups = CardVariantGroup.group([holofoil, other, reverse])
        #expect(groups.count == 2)
        let first = try #require(groups.first)
        #expect(first.variants.map(\.variantName) == ["holofoil", "reverseHolofoil"])
        #expect(groups.last?.variants == [other])
        #expect(first.destinationCard(selected: nil) == nil)
        #expect(first.destinationCard(selected: reverse)?.printingKey == reverse.printingKey)
    }

    @Test
    func `Opening details retains the selected card after clearing search`() async throws {
        let feature = TCGSearch(
            client: .preview(pricingOutcome: .success),
            history: TCGSearchHistoryStore(defaults: nil, now: Date.init),
            logger: TCGLogging.logger(from: TCGSearch.self)
        )
        try await feature.search(
            .init(game: .pokemon, query: "Giratina", languages: [], mode: .card, cursor: nil, rarity: nil)
        )
        .get()
        let card = try #require(feature.results.first)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: nil)
        )
        model.showDetails(of: .init(card: card, variants: [card]))
        feature.clear()
        #expect(model.presentedDetail?.card == card)
        #expect(feature.results.isEmpty)
    }

    @Test
    func `Opening and closing the image preserves the selected detail`() {
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: nil)
        )
        model.showDetails(of: .init(card: card, variants: [card]))
        model.exploreImage(of: .init(card: card, variants: [card]))
        #expect(model.presentedImage?.card == card)
        model.presentedImage = nil
        #expect(model.presentedDetail?.card == card)
    }

    @Test
    func `Opening the image directly does not open details`() {
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: nil)
        )
        model.exploreImage(of: .init(card: card, variants: [card]))
        #expect(model.presentedImage?.directArtworkURL == card.imageURL)
        #expect(model.presentedDetail == nil)
    }

    @Test
    func `Missing artwork does not open exploration`() {
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: nil)
        )
        let card = PricedCard(
            id: "no-image",
            printingKey: nil,
            catalogPrinting: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .onePiece,
            name: "Nami",
            cardNumber: "OP01-016",
            setName: nil,
            rarity: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            variantName: nil,
            imageURL: nil,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: nil,
            pricedOn: .distantPast,
            pricedOnText: "—",
            fetchedAtText: "—"
        )
        model.exploreImage(of: .init(card: card, variants: [card]))
        #expect(model.presentedImage == nil)
    }

    @Test
    func `Grouped presentation retains every variant and resolves only the selected artwork`() throws {
        let group = try #require(SearchVariantFixtures.groups(count: 5).first)
        let model = TCGSearchScreenModel(
            preferences: nil,
            debounce: CardQueryConfiguration.queryDebounce,
            gameSelection: .init(preferences: nil)
        )
        model.showDetails(of: group)
        model.exploreImage(of: group)
        let image = try #require(model.presentedImage)
        let alternate = try #require(group.variants.last)
        #expect(image.variants.count == 5)
        #expect(image.directArtworkURL == nil)
        #expect(image.artworkURL(for: alternate.id) == alternate.imageURL)
        let alternateURL = try #require(alternate.imageURL)
        #expect(!image.collageURLs.contains(alternateURL))
        #expect(image.artworkURL(for: "unknown") == nil)
        model.presentedImage = nil
        #expect(model.presentedDetail?.variants == group.variants)
    }

    @Test
    func `Details hide the alternative artwork picker when the selected variant has an image`() {
        let foil = SearchVariantFixtures.variant(0, image: nil, hasArtwork: true, price: nil)
        let alternate = SearchVariantFixtures.variant(1, image: nil, hasArtwork: true, price: nil)
        let group = CardVariantGroup(card: alternate, variants: [foil, alternate])

        #expect(!group.canExploreAlternativeArtwork)
    }

    @Test
    func `Details offer the artwork picker only when another variant has artwork`() {
        let foil = SearchVariantFixtures.variant(0, image: nil, hasArtwork: true, price: nil)
        let alternate = SearchVariantFixtures.variant(1, image: nil, hasArtwork: false, price: nil)
        let other = SearchVariantFixtures.variant(2, image: nil, hasArtwork: false, price: nil)

        #expect(CardVariantGroup(card: alternate, variants: [foil, alternate]).canExploreAlternativeArtwork)
        #expect(!CardVariantGroup(card: alternate, variants: [alternate, other]).canExploreAlternativeArtwork)
        #expect(!CardVariantGroup(card: alternate, variants: [alternate]).canExploreAlternativeArtwork)
    }

    @Test
    func `Details keep the chosen variant and use its latest result for Add`() {
        let foil = SearchVariantFixtures.variant(0, image: nil, hasArtwork: true, price: nil)
        let alternate = SearchVariantFixtures.variant(1, image: nil, hasArtwork: true, price: nil)
        let refreshed = SearchVariantFixtures.variant(1, image: nil, hasArtwork: true, price: "$250.00")
        let group = CardVariantGroup(card: foil, variants: [foil, alternate])
        #expect(group.destinationCard(selected: nil) == nil)
        #expect(CardVariantGroup(card: foil, variants: [foil]).destinationCard(selected: nil) == foil)
        let choice = group.destinationCard(selected: alternate)
        #expect(choice == alternate)
        #expect(TCGSearchDetailView<EmptyView>.latestCard(for: alternate, in: [foil]) == alternate)
        let selected = TCGSearchDetailView<EmptyView>.latestCard(for: alternate, in: [foil, refreshed])
        #expect(selected.id == alternate.id)
        #expect(selected.imageURL == alternate.imageURL)
        #expect(selected.displayHeadline?.amountText == "$250.00")
    }

    @Test
    func `Details reuse the exact printing from a new day of search results`() {
        let key = String(repeating: "a", count: 64)
        let yesterday = pricedCard(id: "yesterday", key: key, isWishlisted: nil)
        let today = pricedCard(id: "today", key: key, isWishlisted: nil)
        let otherArtwork = pricedCard(id: "regular", key: String(repeating: "b", count: 64), isWishlisted: nil)
        #expect(TCGSearchDetailView<EmptyView>.latestCard(for: yesterday, in: [otherArtwork]) == yesterday)
        #expect(TCGSearchDetailView<EmptyView>.latestCard(for: yesterday, in: [otherArtwork, today]) == today)
    }

    @Test(arguments: [true, false])
    func `Acquisition uses the membership returned with the search card`(saved: Bool) {
        let key = String(repeating: "a", count: 64)
        let card = pricedCard(id: "selected", key: key, isWishlisted: saved)
        let model = WishlistDetailModel(isWishlistEntry: false)
        #expect(model.prepareAcquisition(for: card) == saved)
        #expect((model.acquiredPrintingKey == key) == saved)
    }

    @Test
    func `Acquisition from Wishlist already knows the card is saved`() {
        let key = String(repeating: "a", count: 64)
        let card = pricedCard(id: "selected", key: key, isWishlisted: nil)
        let model = WishlistDetailModel(isWishlistEntry: true)
        #expect(model.prepareAcquisition(for: card))
        #expect(model.acquiredPrintingKey == key)
    }

    private func pricedCard(id: String, key: String, isWishlisted: Bool?) -> PricedCard {
        PricedCard(
            id: id,
            printingKey: key,
            catalogPrinting: nil,
            variantGroupKey: nil,
            isWishlisted: isWishlisted,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .onePiece,
            name: "Monkey.D.Luffy",
            cardNumber: "OP05-119",
            setName: nil,
            rarity: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            variantName: nil,
            imageURL: nil,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: nil,
            pricedOn: .distantPast,
            pricedOnText: "—",
            fetchedAtText: "—"
        )
    }

    private var card: PricedCard {
        PricedCard(
            id: "artwork",
            printingKey: nil,
            catalogPrinting: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .pokemon,
            name: "Giratina",
            cardNumber: "186/196",
            setName: nil,
            rarity: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            variantName: nil,
            imageURL: URL(string: "https://images.example.com/card.png")!,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: nil,
            pricedOn: .distantPast,
            pricedOnText: "—",
            fetchedAtText: "—"
        )
    }
}

enum SearchVariantFixtures {
    static func groups(count: Int) -> [CardVariantGroup] {
        CardVariantGroup.group((0..<count).map { variant($0, image: nil, hasArtwork: true, price: nil) })
    }

    static func pokemon(_ id: String, group: String, name: String) -> PricedCard {
        PricedCard(
            id: id,
            printingKey: id,
            catalogPrinting: nil,
            variantGroupKey: group,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .pokemon,
            name: "Xerneas",
            cardNumber: "012/028",
            setName: nil,
            rarity: nil,
            illustrator: nil,
            englishSearchAlias: nil,
            variantName: name,
            imageURL: nil,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: nil,
            pricedOn: .distantPast,
            pricedOnText: "—",
            fetchedAtText: "—"
        )
    }

    static func variant(_ index: Int, image: Int?, hasArtwork: Bool, price: String?) -> PricedCard {
        let display = PricedCardDisplay(
            preferredCurrency: .usd,
            headline: .init(amountText: price ?? "$\(5 + index * 25).00", currency: .usd),
            headlineText: nil,
            market: nil,
            conditionPrices: nil,
            conditionValues: nil,
            gradedPrices: nil,
            conversionUnavailable: false
        )
        return makeVariant(
            index,
            artwork: hasArtwork ? URL(string: "https://images.example.com/zoro-\(image ?? index).png") : nil,
            display: display,
            ownedConditionQuantities: nil
        )
    }

    static func pricedVariant(
        _ index: Int,
        display: PricedCardDisplay,
        ownedConditionQuantities: [CardConditionQuantity]?
    ) -> PricedCard {
        makeVariant(
            index,
            artwork: URL(string: "https://images.example.com/zoro-\(index).png"),
            display: display,
            ownedConditionQuantities: ownedConditionQuantities
        )
    }

    private static func makeVariant(
        _ index: Int,
        artwork: URL?,
        display: PricedCardDisplay,
        ownedConditionQuantities: [CardConditionQuantity]?
    ) -> PricedCard {
        PricedCard(
            id: "zoro-\(index)",
            printingKey: nil,
            catalogPrinting: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: ownedConditionQuantities,
            catalogSets: nil,
            game: .onePiece,
            name: "Roronoa Zoro",
            cardNumber: "OP01-025",
            setName: nil,
            rarity: "Super Rare",
            illustrator: index == 1 ? "Akira Egawa" : nil,
            englishSearchAlias: nil,
            variantName: index == 0 ? "foil" : "altArt \(index)",
            imageURL: artwork,
            marketEstimate: nil,
            conditionEstimates: nil,
            display: display,
            pricedOn: .distantPast,
            pricedOnText: "—",
            fetchedAtText: "—"
        )
    }
}
