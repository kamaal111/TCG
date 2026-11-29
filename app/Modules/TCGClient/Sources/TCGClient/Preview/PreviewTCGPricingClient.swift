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
            $0.game == game && (selected.isEmpty || selected.contains(.english))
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
            isWishlisted: nil,
            game: .onePiece,
            name: "Marshall.D.Teach",
            cardNumber: "OP09-093",
            setName: "Emperors in the New World",
            rarity: "Manga Rare",
            illustrator: nil,
            englishSearchAlias: nil,
            variantName: nil,
            imageURL: URL(string: "https://example.com/cards/marshall-d-teach.png"),
            headline: .init(amount: 8.75, currency: .usd, metric: .lowestNearMint),
            market: .init(
                condition: .nearMint,
                currency: .usd,
                low: 8.75,
                market: 9.60,
                trend7d: .init(priceChange: 0.10, percentChange: 1.05),
                trend30d: .init(priceChange: 0.85, percentChange: 9.71)
            ),
            conditionPrices: nil,
            conditionValues: nil,
            display: nil,
            pricedOn: fixedDate,
            fetchedAt: fixedDate
        ),
        PricedCard(
            id: "00000000-0000-0000-0000-000000000002",
            printingKey: nil,
            isWishlisted: nil,
            game: .pokemon,
            name: "Giratina VSTAR",
            cardNumber: "GG69",
            setName: "Crown Zenith",
            rarity: "Secret Rare",
            illustrator: "Akira Egawa",
            englishSearchAlias: nil,
            variantName: nil,
            imageURL: URL(string: "https://example.com/cards/giratina-vstar.png"),
            headline: .init(amount: 146.69, currency: .usd, metric: .lowestNearMint),
            market: .init(
                condition: .nearMint,
                currency: .usd,
                low: 146.69,
                market: 172.42,
                trend7d: .init(priceChange: 7.36, percentChange: 4.46),
                trend30d: .init(priceChange: 13.88, percentChange: 8.75)
            ),
            conditionPrices: nil,
            conditionValues: nil,
            display: nil,
            pricedOn: fixedDate,
            fetchedAt: fixedDate
        ),
    ]

    private static let fixedDate = Date(timeIntervalSince1970: 1_753_267_800)
}
