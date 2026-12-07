import SwiftUI
import TCGPreferences
import TCGSnapshotTesting
import TCGTestUtils
import Testing

@testable import TCGClient

@Suite("Currency amount snapshots", .tags(.snapshot))
@MainActor
struct TCGCurrencyAmountSnapshotTests {
    @Test
    func `Renders converted prices and missing-rate fallback`() async {
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            VStack(alignment: .leading, spacing: 20) {
                CurrencyAmount("€10.00", currency: .eur, label: nil, conversionUnavailable: false)
                CurrencyAmount(low: "€10.00", market: "€14.00", currency: .eur, conversionUnavailable: false)
                CurrencyAmount(12.5, currency: .gbp, label: nil, conversionUnavailable: true)
                CurrencyAmount(low: "£12.50", market: "£17.00", currency: .gbp, conversionUnavailable: true)
            }
            .padding(24)
        }
    }
}
