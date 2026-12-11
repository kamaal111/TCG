//
//  PreviewTCGPricingClient.swift
//  TCGClient
//

import Foundation

struct PreviewTCGPricingClient: TCGPricingClient {
    let outcome: PreviewTCGPricingOutcome

    func search(_ request: PricingSearchQuery) async -> Result<
        CardSearchResult, SearchPricingErrors
    > {
        let game = request.game
        let selected = ClientCardLanguage.normalized(request.languages, for: game)
        let scope = Self.samplePricedCards.filter {
            (game == nil || $0.game == game) && (selected.isEmpty || selected.contains(.english))
        }
        return switch outcome {
        case .success:
            .success(
                CardSearchResult(
                    matches: scope.filter {
                        request.rarity?.matches($0.rarity) != false && Self.matches($0, request: request)
                    },
                    nextCursor: nil,
                    availableRarities: request.mode == .illustrator ? nil : Set(scope.compactMap(\.rarity))
                )
            )
        case .empty, .noResults:
            .success(
                CardSearchResult(matches: [], nextCursor: nil, availableRarities: nil)
            )
        case .unauthorized:
            .failure(.unauthorized)
        case .serverUnavailable:
            .failure(.unavailable)
        }
    }

    private static func matches(_ card: PricedCard, request: PricingSearchQuery) -> Bool {
        switch request.mode {
        case .card:
            return true
        case .illustrator:
            return card.game == .pokemon && card.illustrator?.localizedCaseInsensitiveContains(request.query) == true
        case .all:
            let nameAndNumber = "\(card.name) \(card.cardNumber)"
            return nameAndNumber.localizedCaseInsensitiveContains(request.query)
                || (card.game == .pokemon && card.illustrator?.localizedCaseInsensitiveContains(request.query) == true)
        }
    }

    static let samplePricedCards = [
        PricedCard(
            id: "00000000-0000-0000-0000-000000000001",
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .onePiece,
            name: "Marshall.D.Teach",
            cardNumber: "OP09-093",
            setName: "Emperors in the New World",
            rarity: "Manga Rare",
            illustrator: nil,
            englishSearchAlias: nil,
            variantName: nil,
            imageURL: URL(string: "https://example.com/cards/marshall-d-teach.png"),
            marketEstimate: .init(amount: 9.60, currency: .usd),
            conditionEstimates: nil,
            display: .init(
                preferredCurrency: .usd,
                headline: .init(amountText: "$8.75", currency: .usd),
                headlineText: "$8.75",
                market: .init(
                    condition: .nearMint,
                    currency: .usd,
                    lowText: "$8.75",
                    marketText: "$9.60",
                    trend7d: .init(priceChangeText: "$0.10", percentChange: 1.05, trend: .up),
                    trend30d: .init(priceChangeText: "$0.85", percentChange: 9.71, trend: .up)
                ),
                conditionPrices: nil,
                conditionValues: nil,
                gradedPrices: nil,
                conversionUnavailable: false
            ),
            pricedOn: fixedDate,
            pricedOnText: "Jul 23, 2025",
            fetchedAtText: "Jul 23, 2025 at 10:50 AM",
            language: nil
        ),
        PricedCard(
            id: "00000000-0000-0000-0000-000000000002",
            printingKey: nil,
            variantGroupKey: nil,
            isWishlisted: nil,
            ownedConditionQuantities: nil,
            catalogSets: nil,
            game: .pokemon,
            name: "Giratina VSTAR",
            cardNumber: "GG69",
            setName: "Crown Zenith",
            rarity: "Secret Rare",
            illustrator: "Akira Egawa",
            englishSearchAlias: nil,
            variantName: nil,
            imageURL: URL(string: "https://example.com/cards/giratina-vstar.png"),
            marketEstimate: .init(amount: 172.42, currency: .usd),
            conditionEstimates: nil,
            display: .init(
                preferredCurrency: .usd,
                headline: .init(amountText: "$146.69", currency: .usd),
                headlineText: "$146.69",
                market: .init(
                    condition: .nearMint,
                    currency: .usd,
                    lowText: "$146.69",
                    marketText: "$172.42",
                    trend7d: .init(priceChangeText: "$7.36", percentChange: 4.46, trend: .up),
                    trend30d: .init(priceChangeText: "$13.88", percentChange: 8.75, trend: .up)
                ),
                conditionPrices: nil,
                conditionValues: nil,
                gradedPrices: nil,
                conversionUnavailable: false
            ),
            pricedOn: fixedDate,
            pricedOnText: "Jul 23, 2025",
            fetchedAtText: "Jul 23, 2025 at 10:50 AM",
            language: nil
        ),
    ]

    private static let fixedDate = Date(timeIntervalSince1970: 1_753_267_800)
}
