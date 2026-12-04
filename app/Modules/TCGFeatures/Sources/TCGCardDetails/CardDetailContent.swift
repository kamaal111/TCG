import KamaalUI
import SwiftUI
import TCGClient
import TCGCurrency
import TCGDesignSystem

package struct CardEnglishNameRow: View {
    let name: String?

    package init(name: String?) {
        self.name = name
    }

    package var body: some View {
        if let name {
            LabeledContent {
                Text(verbatim: name)
            } label: {
                Text("English name", bundle: .module)
            }
        }
    }
}

public struct CardDetailMetadata {
    let name: String
    let game: ClientCardGame
    let cardNumber: String
    let illustrator: String?
    fileprivate let englishName: String?
    let rarity: String?
    let imageURL: URL?

    public init(card: PricedCard) {
        name = card.name
        game = card.game
        cardNumber = card.cardNumber
        illustrator = card.illustrator
        englishName = card.englishSearchAlias
        rarity = card.rarity
        imageURL = card.imageURL
    }

    public init(ownedCard: CardWithPrice) {
        name = ownedCard.card.name
        game = ownedCard.card.game
        cardNumber = ownedCard.card.cardNumber
        illustrator = ownedCard.card.illustrator
        englishName = ownedCard.card.englishSearchAlias ?? ownedCard.price?.price?.englishSearchAlias
        rarity = ownedCard.price?.price?.rarity
        imageURL = ownedCard.imageURL
    }
}

public struct CardDetailContent<Supplemental: View>: View {
    @Environment(\.locale) private var locale
    @Environment(\.tcgPricePrivacy) private var pricePrivacy
    @State private var presentedImageURL: URL?
    private let metadata: CardDetailMetadata
    private let card: PricedCard?
    private let ownedQuantities: [CardConditionQuantity]?
    private let catalogOwnedQuantities: [CardCondition: Int]
    private let supplemental: Supplemental

    public init(
        metadata: CardDetailMetadata,
        price: PricedCard?,
        ownedQuantities: [CardConditionQuantity]?,
        catalogOwnedQuantities: [CardConditionQuantity]?,
        @ViewBuilder supplemental: () -> Supplemental
    ) {
        self.metadata = metadata
        card = price
        self.ownedQuantities = ownedQuantities
        self.catalogOwnedQuantities = CardConditionQuantity.totals(catalogOwnedQuantities ?? [])
        self.supplemental = supplemental()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                CardArtworkView(
                    url: metadata.imageURL,
                    onExplore: { presentedImageURL = metadata.imageURL }
                )
                .ktakeWidthEagerly()
                .frame(height: 280)

                VStack(alignment: .leading, spacing: 12) {
                    Text(metadata.name).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    LabeledContent {
                        Text(metadata.game.title)
                    } label: {
                        Text("Game", bundle: .module)
                    }
                    LabeledContent {
                        Text(metadata.cardNumber)
                    } label: {
                        Text("Card number", bundle: .module)
                    }
                    if let illustrator = metadata.illustrator {
                        LabeledContent {
                            Text(verbatim: illustrator)
                        } label: {
                            Text("Illustrator", bundle: .module)
                        }
                    }
                    CardEnglishNameRow(name: metadata.englishName)
                    if let rarity = metadata.rarity {
                        LabeledContent {
                            Text(rarity)
                        } label: {
                            Text("Rarity", bundle: .module)
                        }
                    }
                }

                supplemental

                if pricePrivacy?.hidePrices != true, let card {
                    pricing(card)
                }
            }
            .textSelection(.enabled)
            .padding(24)
            .frame(maxWidth: 640)
            .ktakeWidthEagerly()
        }
        .cardImage(url: $presentedImageURL)
    }

    @ViewBuilder
    private func pricing(_ card: PricedCard) -> some View {
        let gradedPrices = card.displayGradedPrices
        if gradedPrices.isEmpty || card.displayHeadline != nil || !card.displayConditionPrices.isEmpty
            || card.displayConditionValues?.isEmpty == false
        {
            rawPricing(card)
        }
        if !gradedPrices.isEmpty {
            gradedPricing(gradedPrices)
        }
        pricingDates(card)
    }

    private func rawPricing(_ card: PricedCard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pricing", bundle: .module).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let ownedQuantities, let values = card.displayConditionValues {
                ownedPricing(ownedQuantities, values: values)
            } else if ownedQuantities == nil, card.display?.conditionPrices != nil || card.displayConditionValues != nil
            {
                conditionPricing(card.displayConditionPrices, values: card.displayConditionValues ?? [])
            } else if card.display?.conditionPrices != nil {
                if !card.displayConditionPrices.contains(where: { $0.lowText != nil || $0.marketText != nil }) {
                    Text("No price", bundle: .module).foregroundStyle(.secondary)
                }
                ForEach(card.displayConditionPrices, id: \.condition) { quote in
                    conditionQuote(quote)
                }
            } else {
                summaryPricing(card)
            }
        }
    }

    private func gradedPricing(_ quotes: [GradedPrice]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Graded prices", bundle: .module).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ForEach(Array(quotes.enumerated()), id: \.offset) { _, quote in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: "\(quote.company) \(quote.grade.formatted(.number.locale(locale)))")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    quoteAmounts(
                        low: quote.lowText,
                        market: quote.marketText,
                        currency: quote.currency,
                        conversionUnavailable: conversionUnavailable(for: quote.currency)
                    )
                    if let population = quote.population {
                        LabeledContent {
                            Text(population, format: .number).monospacedDigit()
                        } label: {
                            Text("Population", bundle: .module)
                        }
                    }
                }
            }
        }
    }

    private func summaryPricing(_ card: PricedCard) -> some View {
        Group {
            if let headline = card.displayHeadline {
                price(
                    amount: headline.amountText,
                    currency: headline.currency,
                    conversionUnavailable: card.conversionUnavailable
                ) {
                    let label = Text("Lowest Near Mint", bundle: .module)
                    if card.displayMarket?.condition == .nearMint {
                        label
                    } else {
                        catalogConditionLabel(label, condition: .nearMint)
                    }
                }
            }
            if let market = card.displayMarket {
                LabeledContent {
                    catalogConditionLabel(Text(market.condition.title), condition: market.condition)
                } label: {
                    Text("Condition", bundle: .module)
                }
                quoteAmounts(market, conversionUnavailable: card.conversionUnavailable)
            }
            if card.displayHeadline == nil && card.displayMarket?.lowText == nil
                && card.displayMarket?.marketText == nil
            {
                Text("No price", bundle: .module).foregroundStyle(.secondary)
            }
        }
    }

    private func pricingDates(_ card: PricedCard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent {
                Text(verbatim: card.pricedOnText)
            } label: {
                Text("Pricing date", bundle: .module)
            }
            LabeledContent {
                Text(verbatim: card.fetchedAtText)
            } label: {
                Text("Last fetched", bundle: .module)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private func ownedPricing(_ quantities: [CardConditionQuantity], values: [ConditionValue]) -> some View {
        ForEach(quantities, id: \.condition) { quantity in
            LabeledContent {
                if let value = values.first(where: { $0.condition == quantity.condition }) {
                    VStack(alignment: .trailing, spacing: 4) {
                        CurrencyAmount(
                            value.amountText,
                            currency: value.currency,
                            label: nil,
                            conversionUnavailable: value.conversionUnavailable == true
                        )
                        .monospacedDigit()
                        Text("Per copy", bundle: .module).font(.caption).foregroundStyle(.secondary)
                        switch value.basis {
                        case .market: EmptyView()
                        case .low:
                            Text("Lowest available price", bundle: .module).font(.caption).foregroundStyle(.secondary)
                        case .adjusted, .interpolated:
                            Text("Estimated", bundle: .module).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text("No price", bundle: .module).foregroundStyle(.secondary)
                }
            } label: {
                Text("\(quantity.condition.title) ×\(quantity.quantity)", bundle: .module)
            }
        }
    }

    private func conditionPricing(_ quotes: [MarketPrice], values: [ConditionValue]) -> some View {
        ForEach(CardCondition.allCases, id: \.self) { condition in
            let quote = quotes.first { $0.condition == condition }

            VStack(alignment: .leading, spacing: 8) {
                catalogConditionLabel(conditionHeading(condition), condition: condition)
                    .accessibilityAddTraits(.isHeader)
                if let quote, let amount = quote.lowText ?? quote.marketText {
                    catalogQuoteAmount(quote, amount: amount)
                } else if let value = values.first(where: { $0.condition == condition }) {
                    HStack(alignment: .top, spacing: 0) {
                        Text(verbatim: "~")
                            .accessibilityLabel(Text("Estimated price", bundle: .module))
                        CurrencyAmount(
                            value.amountText,
                            currency: value.currency,
                            label: nil,
                            conversionUnavailable: value.conversionUnavailable == true
                        )
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                } else {
                    Text("No price", bundle: .module).foregroundStyle(.secondary)
                }
                if let quote {
                    quoteMovements(quote, conversionUnavailable: conversionUnavailable(for: quote.currency))
                }
            }
        }
    }

    private func catalogQuoteAmount(_ quote: MarketPrice, amount: String) -> some View {
        let conversionUnavailable = conversionUnavailable(for: quote.currency)
        let currencyAmount: CurrencyAmount
        if let low = quote.lowText, let market = quote.marketText {
            currencyAmount = CurrencyAmount(
                low: low,
                market: market,
                currency: quote.currency,
                conversionUnavailable: conversionUnavailable
            )
        } else {
            currencyAmount = CurrencyAmount(
                amount,
                currency: quote.currency,
                label: nil,
                conversionUnavailable: conversionUnavailable
            )
        }
        return currencyAmount.monospacedDigit()
    }

    private func conditionHeading(_ condition: CardCondition) -> Text {
        Text(condition.title).font(.headline)
    }

    @ViewBuilder
    private func catalogConditionLabel(_ label: Text, condition: CardCondition) -> some View {
        if let quantity = catalogOwnedQuantities[condition], quantity > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                label
                Text("\(quantity) owned", bundle: .module)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        } else {
            label
        }
    }

    private func conditionQuote(_ quote: MarketPrice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            conditionHeading(quote.condition).accessibilityAddTraits(.isHeader)
            quoteAmounts(quote, conversionUnavailable: conversionUnavailable(for: quote.currency))
        }
    }

    @ViewBuilder
    private func quoteAmounts(_ quote: MarketPrice, conversionUnavailable: Bool) -> some View {
        quoteAmounts(
            low: quote.lowText,
            market: quote.marketText,
            currency: quote.currency,
            conversionUnavailable: conversionUnavailable
        )
        quoteMovements(quote, conversionUnavailable: conversionUnavailable)
    }

    @ViewBuilder
    private func quoteAmounts(
        low: String?,
        market: String?,
        currency: Currency,
        conversionUnavailable: Bool
    ) -> some View {
        if let low {
            price(amount: low, currency: currency, conversionUnavailable: conversionUnavailable) {
                Text("Low", bundle: .module)
            }
        }
        if let market {
            price(amount: market, currency: currency, conversionUnavailable: conversionUnavailable) {
                Text("Market", bundle: .module)
            }
        }
    }

    @ViewBuilder
    private func quoteMovements(_ quote: MarketPrice, conversionUnavailable: Bool) -> some View {
        if let movement = quote.trend7d {
            movementRow(
                "7-day change",
                movement: movement,
                currency: quote.currency,
                conversionUnavailable: conversionUnavailable
            )
        }
        if let movement = quote.trend30d {
            movementRow(
                "30-day change",
                movement: movement,
                currency: quote.currency,
                conversionUnavailable: conversionUnavailable
            )
        }
    }

    private func conversionUnavailable(for currency: Currency) -> Bool {
        guard let display = card?.display else { return false }
        return currency != display.preferredCurrency
    }

    private func price<Label: View>(
        amount: String,
        currency: Currency,
        conversionUnavailable: Bool,
        @ViewBuilder label: () -> Label
    ) -> some View {
        LabeledContent {
            CurrencyAmount(
                amount,
                currency: currency,
                label: nil,
                conversionUnavailable: conversionUnavailable
            )
            .monospacedDigit()
        } label: {
            label()
        }
    }

    private func movementRow(
        _ title: LocalizedStringKey,
        movement: PriceMovement,
        currency: Currency,
        conversionUnavailable: Bool
    ) -> some View {
        LabeledContent {
            VStack(alignment: .trailing, spacing: 4) {
                CurrencyAmount(
                    movement.priceChangeText,
                    currency: currency,
                    label: nil,
                    conversionUnavailable: conversionUnavailable
                )
                Text(movement.percentChange / 100, format: .percent.precision(.fractionLength(1)))
                Label(movement.trend.title, systemImage: movement.trend.systemImage)
                    .font(.caption)
            }
            .monospacedDigit()
        } label: {
            Text(title, bundle: .module)
        }
    }
}
