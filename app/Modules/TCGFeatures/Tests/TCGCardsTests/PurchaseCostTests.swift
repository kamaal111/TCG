import Foundation
import TCGClient
import Testing

@testable import TCGCards

struct PurchaseCostTests {
    @Test
    func `Purchase total multiplies each price by its batch quantity`() throws {
        let purchases = [batch(4, quantity: 2, currency: .eur), batch(6, quantity: 1, currency: .eur)]
        let cost = try #require(PurchaseCost(purchases: purchases, currency: .eur, rates: nil))

        #expect(cost.amounts == [.init(value: 14, currency: .eur)])
        #expect(!cost.isPartial)
        #expect(!cost.conversionUnavailable)
    }

    @Test
    func `Zero is a known purchase cost even if another batch is missing its cost`() throws {
        let purchases = [batch(0, quantity: 1, currency: .eur), batch(nil, quantity: 1, currency: .eur)]
        let cost = try #require(PurchaseCost(purchases: purchases, currency: .eur, rates: nil))

        #expect(cost.amounts == [.init(value: 0, currency: .eur)])
        #expect(cost.isPartial)
    }

    @Test
    func `Missing purchase costs provide no fallback`() {
        #expect(PurchaseCost(purchases: [batch(nil, quantity: 1, currency: .eur)], currency: .eur, rates: nil) == nil)
    }

    @Test
    func `Cached exchange rates combine purchase costs in the preferred currency`() throws {
        let rates = ExchangeRates(date: "2026-07-20", rates: ["EUR": 1, "USD": 2])
        let purchases = [batch(4, quantity: 1, currency: .eur), batch(6, quantity: 1, currency: .usd)]
        let cost = try #require(PurchaseCost(purchases: purchases, currency: .eur, rates: rates))

        #expect(cost.amounts == [.init(value: 7, currency: .eur)])
        #expect(!cost.conversionUnavailable)
    }

    @Test
    func `Missing exchange rates leave amounts grouped in their original currencies`() throws {
        let purchases = [batch(4, quantity: 1, currency: .eur), batch(6, quantity: 1, currency: .usd)]
        let cost = try #require(PurchaseCost(purchases: purchases, currency: .eur, rates: nil))

        #expect(cost.amounts == [.init(value: 4, currency: .eur), .init(value: 6, currency: .usd)])
        #expect(cost.conversionUnavailable)
    }

    private func batch(_ price: Decimal?, quantity: Int, currency: Currency) -> CardPurchase {
        .init(
            id: nil,
            condition: .nearMint,
            quantity: quantity,
            purchasePrice: price,
            currency: currency,
            automaticPriceDate: nil,
            displayPrice: nil
        )
    }
}
