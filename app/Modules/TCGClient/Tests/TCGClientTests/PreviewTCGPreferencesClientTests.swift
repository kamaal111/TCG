import Testing

@testable import TCGClient

@Suite("Preview currency client")
struct PreviewTCGPreferencesClientTests {
    @Test
    func `Preview factory provides currency preferences and fixed exchange rates`() async throws {
        let client = TCGClient.preview(hasValidCredentials: false).preferences
        let initialized = try await client.initialize(.init(preferredCurrency: .jpy)).get()
        #expect(initialized.preferredCurrency == .jpy)
        let updated = try await client.update(.init(preferredCurrency: .eur)).get()
        #expect(updated.preferredCurrency == .eur)
        let rates = try await client.latestRates().get()
        #expect(rates.date == "2026-10-16")
        #expect(rates.convert(12.5, from: .usd, to: .eur) == 10)
    }
}
