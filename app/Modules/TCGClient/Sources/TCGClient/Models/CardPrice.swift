//
//  CardPrice.swift
//  TCGClient
//

import Foundation
import KamaalExtensions

/// Direction a card's market price has moved over a reported period.
///
/// - Example:
///   ```swift
///   let trend = PriceTrend.up
///   print(trend.title)
///   ```
public enum PriceTrend: String, Codable, Hashable, Sendable {
    case up
    case down
    case flat

    /// Human-readable description suitable for display and accessibility.
    ///
    /// - Example:
    ///   ```swift
    ///   PriceTrend.down.title // "Trending down"
    ///   ```
    public var title: String {
        switch self {
        case .up: String(localized: "Trending up")
        case .down: String(localized: "Trending down")
        case .flat: String(localized: "Price is stable")
        }
    }

    /// SF Symbol representing the direction of the movement.
    ///
    /// - Example:
    ///   ```swift
    ///   Image(systemName: PriceTrend.up.systemImage)
    ///   ```
    public var systemImage: String {
        switch self {
        case .up: "arrow.up.right"
        case .down: "arrow.down.right"
        case .flat: "arrow.right"
        }
    }
}

/// Identifies the underlying figure represented by a headline price.
///
/// - Example:
///   ```swift
///   let metric = PriceMetric.lowestNearMint
///   ```
public enum PriceMetric: String, Codable, Hashable, Sendable {
    case lowestNearMint = "lowest_near_mint"
}

/// An ISO 4217 currency supported by pricing, purchase entry, and ECB conversion.
///
/// - Example:
///   ```swift
///   let currency = Currency.usd
///   ```
public enum Currency: String, Codable, CaseIterable, Hashable, Sendable {
    case eur = "EUR"
    case usd = "USD"
    case jpy = "JPY"
    case czk = "CZK"
    case dkk = "DKK"
    case gbp = "GBP"
    case huf = "HUF"
    case pln = "PLN"
    case ron = "RON"
    case sek = "SEK"
    case chf = "CHF"
    case isk = "ISK"
    case nok = "NOK"
    case `try` = "TRY"
    case aud = "AUD"
    case brl = "BRL"
    case cad = "CAD"
    case cny = "CNY"
    case hkd = "HKD"
    case idr = "IDR"
    case ils = "ILS"
    case inr = "INR"
    case krw = "KRW"
    case mxn = "MXN"
    case myr = "MYR"
    case nzd = "NZD"
    case php = "PHP"
    case sgd = "SGD"
    case thb = "THB"
    case zar = "ZAR"

    public static let fallback: Currency = .usd

    public static func initialPreference(locale: Locale) -> Currency {
        locale.currency.flatMap { Currency(rawValue: $0.identifier) } ?? fallback
    }
}

/// A market-price change over one fixed time period.
///
/// - Example:
///   ```swift
///   let movement = PriceMovement(priceChange: 2.50, percentChange: 4.25)
///   movement.trend // .up
///   ```
public struct PriceMovement: Codable, Hashable, Sendable {
    /// Absolute change in the price's currency.
    public let priceChange: Double
    /// Percentage change over the period.
    public let percentChange: Double

    /// Direction derived from ``priceChange``.
    public var trend: PriceTrend {
        if priceChange > 0 { return .up }
        if priceChange < 0 { return .down }
        return .flat
    }

    /// Creates a market movement from its absolute and percentage changes.
    ///
    /// - Parameters:
    ///   - priceChange: Absolute change in the price's currency.
    ///   - percentChange: Percentage change over the period.
    ///
    /// - Example:
    ///   ```swift
    ///   let movement = PriceMovement(priceChange: -1.20, percentChange: -3.50)
    ///   ```
    public init(priceChange: Double, percentChange: Double) {
        self.priceChange = priceChange
        self.percentChange = percentChange
    }

    private enum CodingKeys: String, CodingKey {
        case priceChange = "price_change"
        case percentChange = "percent_change"
    }
}

/// Provider-neutral raw pricing for one condition of the selected printing.
///
/// - Example:
///   ```swift
///   let price = MarketPrice(currency: .usd, low: 10, market: 12)
///   ```
public struct MarketPrice: Codable, Hashable, Sendable {
    /// Raw-card condition used by this price.
    public let condition: CardCondition
    /// Currency shared by all amounts and absolute movements.
    public let currency: Currency
    /// Lowest known price in this condition, when supplied.
    public let low: Double?
    /// Average market price in this condition, when supplied.
    public let market: Double?
    /// Seven-day market movement, when supplied.
    public let trend7d: PriceMovement?
    /// Thirty-day market movement, when supplied.
    public let trend30d: PriceMovement?

    /// Creates normalized market pricing for a base card variant.
    ///
    /// - Parameters:
    ///   - condition: Raw-card condition.
    ///   - currency: Currency for the monetary values.
    ///   - low: Lowest known price.
    ///   - market: Average market price.
    ///   - trend7d: Seven-day market movement.
    ///   - trend30d: Thirty-day market movement.
    ///
    /// - Example:
    ///   ```swift
    ///   let price = MarketPrice(currency: .usd, low: 10, market: 12)
    ///   ```
    public init(
        condition: CardCondition,
        currency: Currency,
        low: Double?,
        market: Double?,
        trend7d: PriceMovement?,
        trend30d: PriceMovement?
    ) {
        self.condition = condition
        self.currency = currency
        self.low = low
        self.market = market
        self.trend7d = trend7d
        self.trend30d = trend30d
    }

    private enum CodingKeys: String, CodingKey {
        case condition
        case currency
        case low
        case market
        case trend7d = "trend_7d"
        case trend30d = "trend_30d"
    }
}

/// The single lowest Near Mint price selected for compact display.
///
/// - Example:
///   ```swift
///   let headline = PriceHeadline(amount: 10, currency: .usd)
///   ```
public struct PriceHeadline: Codable, Hashable, Sendable {
    /// Headline monetary amount.
    public let amount: Double
    /// Currency of ``amount``.
    public let currency: Currency
    /// Market metric represented by ``amount``.
    public let metric: PriceMetric

    /// Creates a headline price.
    ///
    /// - Parameters:
    ///   - amount: Headline monetary amount.
    ///   - currency: Currency of the amount.
    ///   - metric: Underlying pricing metric.
    ///
    /// - Example:
    ///   ```swift
    ///   let headline = PriceHeadline(amount: 10, currency: .usd)
    ///   ```
    public init(amount: Double, currency: Currency, metric: PriceMetric) {
        self.amount = amount
        self.currency = currency
        self.metric = metric
    }
}

public struct ConditionValue: Codable, Hashable, Sendable {
    public enum Basis: String, Codable, Hashable, Sendable {
        case market, low, interpolated, adjusted
    }

    public let condition: CardCondition
    public let currency: Currency
    public let amount: Double
    public let basis: Basis
    public let conversionUnavailable: Bool?

    public init(
        condition: CardCondition,
        currency: Currency,
        amount: Double,
        basis: Basis,
        conversionUnavailable: Bool?
    ) {
        self.condition = condition
        self.currency = currency
        self.amount = amount
        self.basis = basis
        self.conversionUnavailable = conversionUnavailable
    }

    private enum CodingKeys: String, CodingKey {
        case condition, currency, amount, basis
        case conversionUnavailable = "conversion_unavailable"
    }
}

public struct GradedPrice: Codable, Hashable, Sendable {
    public let company: String
    public let grade: Double
    public let currency: Currency
    public let low: Double?
    public let market: Double?
    public let population: Int?

    public init(company: String, grade: Double, currency: Currency, low: Double?, market: Double?, population: Int?) {
        self.company = company
        self.grade = grade
        self.currency = currency
        self.low = low
        self.market = market
        self.population = population
    }
}

public struct PricedCardDisplay: Codable, Hashable, Sendable {
    public let preferredCurrency: Currency
    public let headline: PriceHeadline?
    public internal(set) var headlineText: String?
    public let market: MarketPrice?
    public let conditionPrices: [MarketPrice]?
    public let conditionValues: [ConditionValue]?
    public let gradedPrices: [GradedPrice]?
    public let conversionUnavailable: Bool

    public init(
        preferredCurrency: Currency,
        headline: PriceHeadline?,
        market: MarketPrice?,
        conditionPrices: [MarketPrice]?,
        conditionValues: [ConditionValue]?,
        conversionUnavailable: Bool
    ) {
        self.init(
            preferredCurrency: preferredCurrency,
            headline: headline,
            market: market,
            conditionPrices: conditionPrices,
            conditionValues: conditionValues,
            gradedPrices: nil,
            conversionUnavailable: conversionUnavailable
        )
    }

    public init(
        preferredCurrency: Currency,
        headline: PriceHeadline?,
        market: MarketPrice?,
        conditionPrices: [MarketPrice]?,
        conditionValues: [ConditionValue]?,
        gradedPrices: [GradedPrice]?,
        conversionUnavailable: Bool
    ) {
        self.preferredCurrency = preferredCurrency
        self.headline = headline
        self.market = market
        self.conditionPrices = conditionPrices
        self.conditionValues = conditionValues
        self.gradedPrices = gradedPrices
        self.conversionUnavailable = conversionUnavailable
    }

    private enum CodingKeys: String, CodingKey {
        case preferredCurrency = "preferred_currency"
        case headline, market
        case headlineText = "headline_text"
        case conditionPrices = "condition_prices"
        case conditionValues = "condition_values"
        case gradedPrices = "graded_prices"
        case conversionUnavailable = "conversion_unavailable"
    }
}

/// A card and its normalized daily market pricing.
///
/// - Example:
///   ```swift
///   let card = PricedCard(
///       id: "price-id",
///       game: .pokemon,
///       name: "Charizard",
///       cardNumber: "4",
///       illustrator: nil,
///       pricedOn: .now,
///       fetchedAt: .now
///   )
///   ```
public struct PricedCard: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let printingKey: String?
    public var isWishlisted: Bool?
    public internal(set) var catalogSets: [CatalogSetReference]?
    public let game: ClientCardGame
    public let name: String
    public let setName: String?
    public let cardNumber: String
    public let illustrator: String?
    public let englishSearchAlias: String?
    public let variantName: String?
    public let rarity: String?
    public let imageURL: URL?
    public let headline: PriceHeadline?
    public let market: MarketPrice?
    public let conditionPrices: [MarketPrice]?
    public let conditionValues: [ConditionValue]?
    public let gradedPrices: [GradedPrice]?
    public let display: PricedCardDisplay?
    public let pricedOn: Date
    public let fetchedAt: Date

    /// Creates a priced card returned by search or owned-card pricing.
    ///
    /// - Example:
    ///   ```swift
    ///   let card = PricedCard(
    ///       id: "price-id", game: .pokemon, name: "Charizard", cardNumber: "4",
    ///       illustrator: nil,
    ///       pricedOn: .now, fetchedAt: .now
    ///   )
    ///   ```
    public init(
        id: String,
        printingKey: String?,
        isWishlisted: Bool?,
        game: ClientCardGame,
        name: String,
        cardNumber: String,
        setName: String?,
        rarity: String?,
        illustrator: String?,
        englishSearchAlias: String?,
        variantName: String?,
        imageURL: URL?,
        headline: PriceHeadline?,
        market: MarketPrice?,
        conditionPrices: [MarketPrice]?,
        conditionValues: [ConditionValue]?,
        display: PricedCardDisplay?,
        pricedOn: Date,
        fetchedAt: Date
    ) {
        self.init(
            id: id,
            printingKey: printingKey,
            isWishlisted: isWishlisted,
            game: game,
            name: name,
            cardNumber: cardNumber,
            setName: setName,
            rarity: rarity,
            illustrator: illustrator,
            englishSearchAlias: englishSearchAlias,
            variantName: variantName,
            imageURL: imageURL,
            headline: headline,
            market: market,
            conditionPrices: conditionPrices,
            conditionValues: conditionValues,
            gradedPrices: nil,
            display: display,
            pricedOn: pricedOn,
            fetchedAt: fetchedAt
        )
    }

    public init(
        id: String,
        printingKey: String?,
        isWishlisted: Bool?,
        game: ClientCardGame,
        name: String,
        cardNumber: String,
        setName: String?,
        rarity: String?,
        illustrator: String?,
        englishSearchAlias: String?,
        variantName: String?,
        imageURL: URL?,
        headline: PriceHeadline?,
        market: MarketPrice?,
        conditionPrices: [MarketPrice]?,
        conditionValues: [ConditionValue]?,
        gradedPrices: [GradedPrice]?,
        display: PricedCardDisplay?,
        pricedOn: Date,
        fetchedAt: Date
    ) {
        self.id = id
        self.printingKey = printingKey
        self.isWishlisted = isWishlisted
        self.game = game
        self.name = name
        self.illustrator = illustrator
        self.englishSearchAlias = englishSearchAlias
        self.variantName = variantName
        self.cardNumber = cardNumber
        self.setName = setName
        self.rarity = rarity
        self.imageURL = imageURL
        self.headline = headline
        self.market = market
        self.conditionPrices = conditionPrices
        self.conditionValues = conditionValues
        self.gradedPrices = gradedPrices
        self.display = display
        self.pricedOn = pricedOn
        self.fetchedAt = fetchedAt
    }

    private enum CodingKeys: String, CodingKey {
        case game
        case name
        case rarity
        case headline
        case market, display
        case conditionPrices = "condition_prices"
        case conditionValues = "condition_values"
        case gradedPrices = "graded_prices"
        case id
        case printingKey = "printing_key"
        case isWishlisted = "is_wishlisted"
        case catalogSets = "catalog_sets"
        case setName = "set_name"
        case illustrator
        case englishSearchAlias = "english_search_alias"
        case variantName = "variant_name"
        case cardNumber = "card_number"
        case imageURL = "image_url"
        case pricedOn = "priced_on"
        case fetchedAt = "fetched_at"
    }

    public var displayHeadline: PriceHeadline? { display?.headline ?? headline }
    public var displayConditionPrices: [MarketPrice] {
        display?.conditionPrices ?? conditionPrices ?? [displayMarket].unpacked()
    }
    public var displayConditionValues: [ConditionValue]? { display?.conditionValues ?? conditionValues }
    public var displayGradedPrices: [GradedPrice] { display?.gradedPrices ?? gradedPrices ?? [] }
    public var displayMarket: MarketPrice? { display?.market ?? market }
    public var conversionUnavailable: Bool { display?.conversionUnavailable ?? false }
}

/// Result of searching for cards and their pricing.
///
/// - Example:
///   ```swift
///   let result = CardSearchResult(matches: [], nextCursor: nil, availableRarities: nil)
///   ```
public struct CardSearchResult: Codable, Hashable, Sendable {
    public let matches: [PricedCard]
    public let availableRarities: Set<String>?
    public let nextCursor: String?

    /// Creates a search result from its ordered matches.
    ///
    /// - Example:
    ///   ```swift
    ///   let result = CardSearchResult(matches: [], nextCursor: nil, availableRarities: nil)
    ///   ```
    public init(matches: [PricedCard], nextCursor: String?, availableRarities: Set<String>?) {
        self.availableRarities = availableRarities
        self.matches = matches
        self.nextCursor = nextCursor
    }
}
