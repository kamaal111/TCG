public struct AccountPreferences: Equatable, Sendable {
    public let preferredCurrency: Currency
    public let maximumImportCardCount: Int?
}

public struct CurrencyPreferencePayload: Codable, Equatable, Sendable {
    public let preferredCurrency: Currency

    public init(preferredCurrency: Currency) {
        self.preferredCurrency = preferredCurrency
    }

    enum CodingKeys: String, CodingKey {
        case preferredCurrency = "preferred_currency"
    }
}
