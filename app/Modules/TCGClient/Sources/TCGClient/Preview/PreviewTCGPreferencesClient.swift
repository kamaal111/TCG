import Foundation

struct PreviewTCGPreferencesClient: TCGPreferencesClient {
    func initialize(_ payload: CurrencyPreferencePayload) async -> Result<AccountPreferences, PreferencesClientError> {
        .success(.init(preferredCurrency: payload.preferredCurrency, maximumImportCardCount: nil))
    }

    func update(_ payload: CurrencyPreferencePayload) async -> Result<AccountPreferences, PreferencesClientError> {
        .success(.init(preferredCurrency: payload.preferredCurrency, maximumImportCardCount: nil))
    }

    func latestRates() async -> Result<ExchangeRates, PreferencesClientError> {
        .success(.init(date: "2026-10-16", rates: ["EUR": 1, "USD": 1.25, "JPY": 150]))
    }
}
