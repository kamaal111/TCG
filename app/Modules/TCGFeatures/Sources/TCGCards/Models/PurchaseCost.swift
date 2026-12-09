import Foundation
import TCGClient

struct PurchaseCost {
    struct Amount: Equatable, Identifiable {
        let value: Decimal
        let currency: Currency

        var id: Currency { currency }
    }

    let amounts: [Amount]
    let isPartial: Bool
    let conversionUnavailable: Bool

    init?(purchases: [CardPurchase], currency: Currency?, rates: ExchangeRates?) {
        var subtotals: [Currency: Decimal] = [:]
        var isPartial = false
        for purchase in purchases {
            guard let price = purchase.purchasePrice, let source = purchase.currency else {
                isPartial = true
                continue
            }
            subtotals[source, default: 0] += price * Decimal(purchase.quantity)
        }
        guard !subtotals.isEmpty else { return nil }

        self.isPartial = isPartial
        let original = subtotals.map { Amount(value: $0.value, currency: $0.key) }
            .sorted { $0.currency.rawValue < $1.currency.rawValue }
        if let currency {
            let converted = original.compactMap { amount in
                amount.currency == currency
                    ? amount.value
                    : rates?.convert(amount.value, from: amount.currency, to: currency)
            }
            if converted.count == original.count {
                amounts = [Amount(value: converted.reduce(0, +), currency: currency)]
                conversionUnavailable = false
                return
            }
        }
        amounts = original
        conversionUnavailable = currency != nil
    }
}
