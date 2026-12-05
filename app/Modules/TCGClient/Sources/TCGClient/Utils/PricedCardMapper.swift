//
//  PricedCardMapper.swift
//  TCGClient
//

import Foundation

enum PricedCardMapper {
    static func makeOwnedPrice(_ apiPrice: Components.Schemas.OwnedCardPrice) -> Result<OwnedCardPrice, UUIDCodingError>
    {
        UUIDCoding.decode(apiPrice.cardId)
            .map { cardID in
                OwnedCardPrice(
                    cardId: cardID,
                    status: makeOwnedStatus(apiPrice.status),
                    price: apiPrice.pricedCard.map(makePricedCard),
                    valuation: apiPrice.valuation.map {
                        OwnedValuation(
                            amountText: $0.amountText,
                            currency: makeCurrency($0.currency),
                            estimated: $0.estimated,
                            conversionUnavailable: $0.conversionUnavailable,
                            purchasePriceChangePercent: $0.purchasePriceChangePercent
                        )
                    }
                )
            }
    }

    static func makePricedCard(_ card: Components.Schemas.PricedCard) -> PricedCard {
        PricedCard(
            id: card.id,
            printingKey: card.printingKey,
            catalogPrinting: card.catalogPrinting.map(CatalogPrintingReference.fromGenerated),
            variantGroupKey: card.variantGroupKey,
            isWishlisted: card.isWishlisted,
            ownedConditionQuantities: card.ownedConditionQuantities?.compactMap { quantity in
                CardCondition(rawValue: quantity.condition.rawValue)
                    .map { CardConditionQuantity(condition: $0, quantity: quantity.quantity) }
            },
            catalogSets: card.catalogSets?.map { CatalogSetReference(id: $0.id, name: $0.name) },
            game: makeGame(card.game),
            name: card.name,
            cardNumber: card.cardNumber,
            setName: card.setName,
            rarity: card.rarity,
            illustrator: card.illustrator,
            englishSearchAlias: card.englishSearchAlias,
            variantName: card.variantName,
            imageURL: card.imageUrl.flatMap(URL.init(string:)),
            marketEstimate: card.market.flatMap { quote in
                quote.market.map { MarketEstimate(amount: $0, currency: makeCurrency(quote.currency)) }
            },
            conditionEstimates: card.conditionValues?.map {
                ConditionEstimate(
                    condition: makeCondition($0.condition),
                    amount: $0.amount,
                    currency: makeCurrency($0.currency)
                )
            },
            display: card.display.map(makeDisplay),
            pricedOn: card.pricedOn,
            pricedOnText: card.display?.pricedOnText
                ?? card.pricedOn?.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt)),
            fetchedAtText: card.display?.fetchedAtText
                ?? card.fetchedAt?.formatted(.dateTime.year().month().day().hour().minute())
        )
    }

    private static func makeDisplay(_ display: Components.Schemas.PricedCardDisplay) -> PricedCardDisplay {
        PricedCardDisplay(
            preferredCurrency: makeCurrency(display.preferredCurrency),
            headline: display.headline.map {
                PriceHeadline(amountText: $0.value2.amountText, currency: makeCurrency($0.value1.currency))
            },
            headlineText: display.headlineText,
            market: display.market.map(makeMarket),
            conditionPrices: display.conditionPrices?.map(makeConditionPrice),
            conditionValues: display.conditionValues?.map(makeConditionValue),
            gradedPrices: display.gradedPrices?.map(makeGradedPrice),
            conversionUnavailable: display.conversionUnavailable
        )
    }

    private static func makeGradedPrice(_ price: Components.Schemas.DisplayGradedPrice) -> GradedPrice {
        GradedPrice(
            company: price.value1.company,
            grade: price.value1.grade,
            currency: makeCurrency(price.value1.currency),
            lowText: price.value2.lowText,
            marketText: price.value2.marketText,
            population: price.value1.population
        )
    }

    private static func makeMarket(_ market: Components.Schemas.DisplayMarketPrice) -> MarketPrice {
        makeQuote(
            condition: .nearMint,
            currency: makeCurrency(market.value1.currency),
            trend7d: market.value1.trend7d,
            trend30d: market.value1.trend30d,
            text: market.value2
        )
    }

    private static func makeConditionPrice(_ price: Components.Schemas.DisplayConditionPrice) -> MarketPrice {
        let condition: CardCondition =
            switch price.value1.condition {
            case .nearMint: .nearMint
            case .excellent: .excellent
            case .good: .good
            case .played: .played
            case .damaged: .damaged
            }
        return makeQuote(
            condition: condition,
            currency: makeCurrency(price.value1.currency),
            trend7d: price.value1.trend7d,
            trend30d: price.value1.trend30d,
            text: price.value2
        )
    }

    private static func makeQuote(
        condition: CardCondition,
        currency: Currency,
        trend7d: Components.Schemas.PriceMovement?,
        trend30d: Components.Schemas.PriceMovement?,
        text: Components.Schemas.PriceQuoteText
    ) -> MarketPrice {
        MarketPrice(
            condition: condition,
            currency: currency,
            lowText: text.lowText,
            marketText: text.marketText,
            trend7d: makeMovement(trend7d, text: text.trend7d),
            trend30d: makeMovement(trend30d, text: text.trend30d)
        )
    }

    private static func makeConditionValue(_ value: Components.Schemas.DisplayConditionValue) -> ConditionValue {
        let basis: ConditionValue.Basis =
            switch value.value1.basis {
            case .market: .market
            case .low: .low
            case .interpolated: .interpolated
            case .adjusted: .adjusted
            }
        return ConditionValue(
            condition: makeCondition(value.value1.condition),
            currency: makeCurrency(value.value1.currency),
            amountText: value.value2.amountText,
            basis: basis,
            conversionUnavailable: value.value1.conversionUnavailable
        )
    }

    private static func makeCondition(_ condition: Components.Schemas.ConditionValue.ConditionPayload) -> CardCondition
    {
        switch condition {
        case .mint: .mint
        case .nearMint: .nearMint
        case .excellent: .excellent
        case .good: .good
        case .played: .played
        case .damaged: .damaged
        }
    }

    static func makeGame(_ game: Components.Schemas.PricedCard.GamePayload) -> ClientCardGame {
        switch game {
        case .onePiece: .onePiece
        case .pokemon: .pokemon
        }
    }

    static func makeOwnedStatus(
        _ status: Components.Schemas.OwnedCardPrice.StatusPayload
    ) -> OwnedCardPriceStatus {
        switch status {
        case .priced: .priced
        case .noMatch: .noMatch
        case .noPrice: .noPrice
        case .unavailable: .unavailable
        }
    }

    private static func makeMovement(
        _ movement: Components.Schemas.PriceMovement?,
        text: Components.Schemas.PriceMovementText?
    ) -> PriceMovement? {
        guard let movement, let text else { return nil }

        return PriceMovement(
            priceChangeText: text.priceChangeText,
            percentChange: movement.percentChange,
            trend: PriceMovement.trend(for: movement.priceChange)
        )
    }

    static func makeCurrency(_ currency: Components.Schemas.Currency) -> Currency {
        switch currency {
        case .eur: .eur
        case .usd: .usd
        case .jpy: .jpy
        case .czk: .czk
        case .dkk: .dkk
        case .gbp: .gbp
        case .huf: .huf
        case .pln: .pln
        case .ron: .ron
        case .sek: .sek
        case .chf: .chf
        case .isk: .isk
        case .nok: .nok
        case ._try: .try
        case .aud: .aud
        case .brl: .brl
        case .cad: .cad
        case .cny: .cny
        case .hkd: .hkd
        case .idr: .idr
        case .ils: .ils
        case .inr: .inr
        case .krw: .krw
        case .mxn: .mxn
        case .myr: .myr
        case .nzd: .nzd
        case .php: .php
        case .sgd: .sgd
        case .thb: .thb
        case .zar: .zar
        }
    }

    static func makeCurrency(_ currency: Components.Schemas.NullableCurrency) -> Currency? {
        switch currency {
        case .eur: .eur
        case .usd: .usd
        case .jpy: .jpy
        case .czk: .czk
        case .dkk: .dkk
        case .gbp: .gbp
        case .huf: .huf
        case .pln: .pln
        case .ron: .ron
        case .sek: .sek
        case .chf: .chf
        case .isk: .isk
        case .nok: .nok
        case ._try: .try
        case .aud: .aud
        case .brl: .brl
        case .cad: .cad
        case .cny: .cny
        case .hkd: .hkd
        case .idr: .idr
        case .ils: .ils
        case .inr: .inr
        case .krw: .krw
        case .mxn: .mxn
        case .myr: .myr
        case .nzd: .nzd
        case .php: .php
        case .sgd: .sgd
        case .thb: .thb
        case .zar: .zar
        case ._empty_: nil
        }
    }

    static func generatedNullableCurrency(
        _ currency: Currency
    ) -> Components.Schemas.NullableCurrency {
        switch currency {
        case .eur: .eur
        case .usd: .usd
        case .jpy: .jpy
        case .czk: .czk
        case .dkk: .dkk
        case .gbp: .gbp
        case .huf: .huf
        case .pln: .pln
        case .ron: .ron
        case .sek: .sek
        case .chf: .chf
        case .isk: .isk
        case .nok: .nok
        case .try: ._try
        case .aud: .aud
        case .brl: .brl
        case .cad: .cad
        case .cny: .cny
        case .hkd: .hkd
        case .idr: .idr
        case .ils: .ils
        case .inr: .inr
        case .krw: .krw
        case .mxn: .mxn
        case .myr: .myr
        case .nzd: .nzd
        case .php: .php
        case .sgd: .sgd
        case .thb: .thb
        case .zar: .zar
        }
    }

    static func generatedCurrency(_ currency: Currency) -> Components.Schemas.Currency {
        switch currency {
        case .eur: .eur
        case .usd: .usd
        case .jpy: .jpy
        case .czk: .czk
        case .dkk: .dkk
        case .gbp: .gbp
        case .huf: .huf
        case .pln: .pln
        case .ron: .ron
        case .sek: .sek
        case .chf: .chf
        case .isk: .isk
        case .nok: .nok
        case .try: ._try
        case .aud: .aud
        case .brl: .brl
        case .cad: .cad
        case .cny: .cny
        case .hkd: .hkd
        case .idr: .idr
        case .ils: .ils
        case .inr: .inr
        case .krw: .krw
        case .mxn: .mxn
        case .myr: .myr
        case .nzd: .nzd
        case .php: .php
        case .sgd: .sgd
        case .thb: .thb
        case .zar: .zar
        }
    }

}
