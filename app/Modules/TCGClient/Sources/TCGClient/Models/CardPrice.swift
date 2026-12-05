//
//  CardPrice.swift
//  TCGClient
//

import Foundation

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

public struct PriceMovement: Codable, Hashable, Sendable {
    public let priceChangeText: String
    public let percentChange: Double
    public let trend: PriceTrend

    public init(priceChangeText: String, percentChange: Double, trend: PriceTrend) {
        self.priceChangeText = priceChangeText
        self.percentChange = percentChange
        self.trend = trend
    }

    static func trend(for change: Double) -> PriceTrend {
        if change > 0 { return .up }
        if change < 0 { return .down }
        return .flat
    }

    private enum CodingKeys: String, CodingKey {
        case trend
        case priceChangeText = "price_change_text"
        case percentChange = "percent_change"
    }
}

public struct MarketPrice: Codable, Hashable, Sendable {
    public let condition: CardCondition
    public let currency: Currency
    public let lowText: String?
    public let marketText: String?
    public let trend7d: PriceMovement?
    public let trend30d: PriceMovement?

    public init(
        condition: CardCondition,
        currency: Currency,
        lowText: String?,
        marketText: String?,
        trend7d: PriceMovement?,
        trend30d: PriceMovement?
    ) {
        self.condition = condition
        self.currency = currency
        self.lowText = lowText
        self.marketText = marketText
        self.trend7d = trend7d
        self.trend30d = trend30d
    }

    private enum CodingKeys: String, CodingKey {
        case condition, currency
        case lowText = "low_text"
        case marketText = "market_text"
        case trend7d = "trend_7d"
        case trend30d = "trend_30d"
    }
}

public struct PriceHeadline: Codable, Hashable, Sendable {
    public let amountText: String
    public let currency: Currency

    public init(amountText: String, currency: Currency) {
        self.amountText = amountText
        self.currency = currency
    }

    private enum CodingKeys: String, CodingKey {
        case currency
        case amountText = "amount_text"
    }
}

public struct ConditionValue: Codable, Hashable, Sendable {
    public enum Basis: String, Codable, Hashable, Sendable {
        case market, low, interpolated, adjusted
    }

    public let condition: CardCondition
    public let currency: Currency
    public let amountText: String
    public let basis: Basis
    public let conversionUnavailable: Bool?

    public init(
        condition: CardCondition,
        currency: Currency,
        amountText: String,
        basis: Basis,
        conversionUnavailable: Bool?
    ) {
        self.condition = condition
        self.currency = currency
        self.amountText = amountText
        self.basis = basis
        self.conversionUnavailable = conversionUnavailable
    }

    private enum CodingKeys: String, CodingKey {
        case condition, currency, basis
        case amountText = "amount_text"
        case conversionUnavailable = "conversion_unavailable"
    }
}

public struct GradedPrice: Codable, Hashable, Sendable {
    public let company: String
    public let grade: Double
    public let currency: Currency
    public let lowText: String?
    public let marketText: String?
    public let population: Int?

    public init(
        company: String,
        grade: Double,
        currency: Currency,
        lowText: String?,
        marketText: String?,
        population: Int?
    ) {
        self.company = company
        self.grade = grade
        self.currency = currency
        self.lowText = lowText
        self.marketText = marketText
        self.population = population
    }

    private enum CodingKeys: String, CodingKey {
        case company, grade, currency, population
        case lowText = "low_text"
        case marketText = "market_text"
    }
}

public struct PricedCardDisplay: Codable, Hashable, Sendable {
    public let preferredCurrency: Currency
    public let headline: PriceHeadline?
    public let headlineText: String?
    public let market: MarketPrice?
    public let conditionPrices: [MarketPrice]?
    public let conditionValues: [ConditionValue]?
    public let gradedPrices: [GradedPrice]?
    public let conversionUnavailable: Bool

    public init(
        preferredCurrency: Currency,
        headline: PriceHeadline?,
        headlineText: String?,
        market: MarketPrice?,
        conditionPrices: [MarketPrice]?,
        conditionValues: [ConditionValue]?,
        gradedPrices: [GradedPrice]?,
        conversionUnavailable: Bool
    ) {
        self.preferredCurrency = preferredCurrency
        self.headline = headline
        self.headlineText = headlineText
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

public struct MarketEstimate: Codable, Hashable, Sendable {
    public let amount: Double?
    public let currency: Currency

    public init(amount: Double?, currency: Currency) {
        self.amount = amount
        self.currency = currency
    }

    private enum CodingKeys: String, CodingKey {
        case amount = "market"
        case currency
    }
}

public struct ConditionEstimate: Codable, Hashable, Sendable {
    public let condition: CardCondition
    public let amount: Double
    public let currency: Currency

    public init(condition: CardCondition, amount: Double, currency: Currency) {
        self.condition = condition
        self.amount = amount
        self.currency = currency
    }
}

public struct PricedCard: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let printingKey: String?
    public let catalogPrinting: CatalogPrintingReference?
    public let variantGroupKey: String?
    public var isWishlisted: Bool?
    public let ownedConditionQuantities: [CardConditionQuantity]?
    public let catalogSets: [CatalogSetReference]?
    public let game: ClientCardGame
    public let name: String
    public let setName: String?
    public let cardNumber: String
    public let illustrator: String?
    public let englishSearchAlias: String?
    public let variantName: String?
    public let rarity: String?
    public let imageURL: URL?
    public let marketEstimate: MarketEstimate?
    public let conditionEstimates: [ConditionEstimate]?
    public let display: PricedCardDisplay?
    public let pricedOn: Date?
    public let pricedOnText: String?
    public let fetchedAtText: String?

    public init(
        id: String,
        printingKey: String?,
        catalogPrinting: CatalogPrintingReference?,
        variantGroupKey: String?,
        isWishlisted: Bool?,
        ownedConditionQuantities: [CardConditionQuantity]?,
        catalogSets: [CatalogSetReference]?,
        game: ClientCardGame,
        name: String,
        cardNumber: String,
        setName: String?,
        rarity: String?,
        illustrator: String?,
        englishSearchAlias: String?,
        variantName: String?,
        imageURL: URL?,
        marketEstimate: MarketEstimate?,
        conditionEstimates: [ConditionEstimate]?,
        display: PricedCardDisplay?,
        pricedOn: Date?,
        pricedOnText: String?,
        fetchedAtText: String?
    ) {
        self.id = id
        self.printingKey = printingKey
        self.catalogPrinting = catalogPrinting
        self.variantGroupKey = variantGroupKey
        self.isWishlisted = isWishlisted
        self.ownedConditionQuantities = ownedConditionQuantities
        self.catalogSets = catalogSets
        self.game = game
        self.name = name
        self.illustrator = illustrator
        self.englishSearchAlias = englishSearchAlias
        self.variantName = variantName
        self.cardNumber = cardNumber
        self.setName = setName
        self.rarity = rarity
        self.imageURL = imageURL
        self.marketEstimate = marketEstimate
        self.conditionEstimates = conditionEstimates
        self.display = display
        self.pricedOn = pricedOn
        self.pricedOnText = pricedOnText
        self.fetchedAtText = fetchedAtText
    }

    private enum CodingKeys: String, CodingKey {
        case game, name, rarity, display, id, illustrator
        case marketEstimate = "market"
        case conditionEstimates = "condition_values"
        case printingKey = "printing_key"
        case catalogPrinting = "catalog_printing"
        case variantGroupKey = "variant_group_key"
        case isWishlisted = "is_wishlisted"
        case ownedConditionQuantities = "owned_condition_quantities"
        case catalogSets = "catalog_sets"
        case setName = "set_name"
        case englishSearchAlias = "english_search_alias"
        case variantName = "variant_name"
        case cardNumber = "card_number"
        case imageURL = "image_url"
        case pricedOn = "priced_on"
        case pricedOnText = "priced_on_text"
        case fetchedAtText = "fetched_at_text"
    }

    public var displayHeadline: PriceHeadline? { display?.headline }
    public var displayConditionPrices: [MarketPrice] {
        display?.conditionPrices ?? displayMarket.map { [$0] } ?? []
    }
    public var displayConditionValues: [ConditionValue]? { display?.conditionValues }
    public var displayGradedPrices: [GradedPrice] { display?.gradedPrices ?? [] }
    public var displayMarket: MarketPrice? { display?.market }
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
